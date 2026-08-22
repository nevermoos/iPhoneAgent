// PersonClusterRepository.swift
// 人物组的持久化与编辑：列表、重命名、合并、置顶，以及聚类结果的整体落盘。

import CoreData
import Foundation

protocol PersonClusterRepository {
    /// 人物组列表（置顶优先，其次成员数降序）。
    func listClusters() async -> [PersonClusterValue]
    /// 读取某人物组的成员照片 localIdentifier（去重）。
    func faces(forCluster clusterID: String) async -> [String]
    /// 给定一张照片，返回它所属的所有人物组（按 displayName 升序）。
    func clusters(forPhoto localIdentifier: String) async -> [PersonClusterValue]
    /// 重命名。
    func rename(clusterID: String, name: String) async throws
    /// 合并：把 source 的成员并入 target，并删除 source。
    func merge(sourceID: String, targetID: String) async throws
    /// 置顶/取消置顶。
    func setPinned(clusterID: String, pinned: Bool) async throws
    /// 用聚类结果整体替换现有人物组（重聚类时调用）。
    func storeClusters(_ results: [PersonClusterResult]) async throws
    /// 人物组代表照片中该人物的人脸框（Vision 归一化坐标，原点左下）。
    /// 供 UI 按「与人脉聚类结果同款」的方式裁切人脸头像。
    func representativeFaceBox(forCluster clusterID: String) async -> CGRect?
}

struct CoreDataPersonClusterRepository: PersonClusterRepository {

    let controller: PersistenceController

    func listClusters() async -> [PersonClusterValue] {
        (try? await controller.performBackgroundRead { context in
            // memberCount 语义 = 该人物出现的照片数（localIdentifier 去重），
            // 与关系图谱 fetchCooccurrence 的 photoCount 口径一致；
            // 不能用 FaceRecord 关系数（同一人一图多脸会被重复计）。
            let faceReq: NSFetchRequest<FaceRecord> = FaceRecord.fetchRequest()
            faceReq.propertiesToFetch = ["personClusterID", "localIdentifier"]
            let faces = try context.fetch(faceReq)
            var photoCountByCluster: [String: Set<String>] = [:]
            for f in faces {
                guard let cid = f.personClusterID,
                      let localID = f.localIdentifier else { continue }
                photoCountByCluster[cid, default: []].insert(localID)
            }

            let req: NSFetchRequest<PersonCluster> = PersonCluster.fetchRequest()
            let all = try context.fetch(req)
            return all.map { cluster in
                PersonClusterValue(
                    clusterID: cluster.clusterID,
                    displayName: cluster.displayName,
                    representativeLocalIdentifier: cluster.representativeLocalIdentifier,
                    memberCount: photoCountByCluster[cluster.clusterID]?.count ?? 0,
                    isPinned: cluster.isPinned
                )
            }.sorted {
                if $0.isPinned != $1.isPinned { return $0.isPinned }
                return $0.memberCount > $1.memberCount
            }
        }) ?? []
    }

    func faces(forCluster clusterID: String) async -> [String] {
        (try? await controller.performBackgroundRead { context in
            let req: NSFetchRequest<FaceRecord> = FaceRecord.fetchRequest()
            req.predicate = NSPredicate(format: "personClusterID == %@", clusterID)
            let all = try context.fetch(req)
            return Array(Set(all.compactMap { $0.localIdentifier }))
        }) ?? []
    }

    func clusters(forPhoto localIdentifier: String) async -> [PersonClusterValue] {
        (try? await controller.performBackgroundRead { context in
            // 先找出该照片的所有人脸记录
            let faceReq: NSFetchRequest<FaceRecord> = FaceRecord.fetchRequest()
            faceReq.predicate = NSPredicate(format: "localIdentifier == %@", localIdentifier)
            let faces = try context.fetch(faceReq)
            // 聚合它们的人物组 ID
            let clusterIDs = Set(faces.compactMap { $0.personClusterID })
            guard !clusterIDs.isEmpty else { return [] }
            let clusterReq: NSFetchRequest<PersonCluster> = PersonCluster.fetchRequest()
            clusterReq.predicate = NSPredicate(format: "clusterID IN %@", clusterIDs)
            let clusters = try context.fetch(clusterReq)
            // memberCount = 去重照片数（与 listClusters 口径一致）。
            let allFaceReq: NSFetchRequest<FaceRecord> = FaceRecord.fetchRequest()
            allFaceReq.predicate = NSPredicate(format: "personClusterID IN %@", clusterIDs)
            allFaceReq.propertiesToFetch = ["personClusterID", "localIdentifier"]
            var photoCountByCluster: [String: Set<String>] = [:]
            for f in try context.fetch(allFaceReq) {
                guard let cid = f.personClusterID,
                      let localID = f.localIdentifier else { continue }
                photoCountByCluster[cid, default: []].insert(localID)
            }
            return clusters
                .map { cluster in
                    PersonClusterValue(
                        clusterID: cluster.clusterID,
                        displayName: cluster.displayName,
                        representativeLocalIdentifier: cluster.representativeLocalIdentifier,
                        memberCount: photoCountByCluster[cluster.clusterID]?.count ?? 0,
                        isPinned: cluster.isPinned
                    )
                }
                .sorted { ($0.displayName ?? "") < ($1.displayName ?? "") }
        }) ?? []
    }

    func rename(clusterID: String, name: String) async throws {
        try await mutateCluster(clusterID) { $0.displayName = name; $0.updatedAt = Date() }
    }

    func setPinned(clusterID: String, pinned: Bool) async throws {
        try await mutateCluster(clusterID) { $0.isPinned = pinned; $0.updatedAt = Date() }
    }

    func merge(sourceID: String, targetID: String) async throws {
        try await controller.performBackgroundTask { context in
            let faceReq: NSFetchRequest<FaceRecord> = FaceRecord.fetchRequest()
            faceReq.predicate = NSPredicate(format: "personClusterID == %@", sourceID)
            let moving = try context.fetch(faceReq)
            let targetReq: NSFetchRequest<PersonCluster> = PersonCluster.fetchRequest()
            targetReq.predicate = NSPredicate(format: "clusterID == %@", targetID)
            guard let target = try context.fetch(targetReq).first else { return }
            for fr in moving {
                fr.personClusterID = targetID
                fr.person = target
            }
            let srcReq: NSFetchRequest<PersonCluster> = PersonCluster.fetchRequest()
            srcReq.predicate = NSPredicate(format: "clusterID == %@", sourceID)
            if let src = try context.fetch(srcReq).first {
                context.delete(src)
            }
            target.updatedAt = Date()
        }
    }

    func storeClusters(_ results: [PersonClusterResult]) async throws {
        try await controller.performBackgroundTask { context in
            // 清空旧分组（FaceRecord 因 Nullify 规则保留，personClusterID 需显式重置）。
            let oldReq: NSFetchRequest<PersonCluster> = PersonCluster.fetchRequest()
            let oldClusters = try context.fetch(oldReq)
            // 保留用户手动打的标签 / 置顶状态，按「代表照片」匹配，避免重新聚类后丢失（人脉里新增/改名的人物不丢）。
            var preserved: [String: (label: String, pinned: Bool)] = [:]
            for c in oldClusters {
                if let rep = c.representativeLocalIdentifier, !rep.isEmpty {
                    preserved[rep] = (c.displayName ?? "", c.isPinned)
                }
            }
            let oldIDs = oldClusters.compactMap { $0.clusterID }
            if !oldIDs.isEmpty {
                let faceResetReq: NSFetchRequest<FaceRecord> = FaceRecord.fetchRequest()
                faceResetReq.predicate = NSPredicate(format: "personClusterID IN %@", oldIDs)
                for fr in try context.fetch(faceResetReq) {
                    fr.personClusterID = nil
                }
            }
            for c in oldClusters { context.delete(c) }

            for result in results {
                let cluster = PersonCluster(context: context)
                cluster.clusterID = result.clusterID
                cluster.representativeLocalIdentifier = result.representativeLocalIdentifier
                // 复用用户此前给同一代表照片打过的人工标签 / 置顶（聚类本身不带标签时恢复），避免每次重新聚类丢失。
                if let p = preserved[result.representativeLocalIdentifier] {
                    cluster.displayName = p.label
                    cluster.isPinned = p.pinned
                } else {
                    cluster.displayName = ""
                    cluster.isPinned = false
                }
                cluster.createdAt = Date()
                cluster.updatedAt = Date()

                // 关键：按人脸记录 id 精确指派，绝不能按 localIdentifier 查——
                // 后者会把同一张合影里属于其他人物的人脸也抢给当前簇，
                // 导致 memberCount 与共现关系（关系图谱）全部错乱。
                if !result.memberFaceIDs.isEmpty {
                    let faceReq: NSFetchRequest<FaceRecord> = FaceRecord.fetchRequest()
                    faceReq.predicate = NSPredicate(format: "id IN %@", result.memberFaceIDs)
                    for fr in try context.fetch(faceReq) {
                        fr.personClusterID = result.clusterID
                        fr.person = cluster
                    }
                } else {
                    // 兼容旧调用（无 faceID）：按照片查出的脸只指派未被认领的，
                    // 避免后处理的簇抢走先处理簇已指派的人脸。
                    let uniqueMembers = Array(Set(result.memberLocalIdentifiers))
                    let faceReq: NSFetchRequest<FaceRecord> = FaceRecord.fetchRequest()
                    faceReq.predicate = NSPredicate(format: "localIdentifier IN %@ AND personClusterID == nil", uniqueMembers)
                    for fr in try context.fetch(faceReq) {
                        fr.personClusterID = result.clusterID
                        fr.person = cluster
                    }
                }
            }
        }
    }

    func representativeFaceBox(forCluster clusterID: String) async -> CGRect? {
        (try? await controller.performBackgroundRead { context in
            // 先取该人物组的代表照片 localIdentifier。
            let clusterReq: NSFetchRequest<PersonCluster> = PersonCluster.fetchRequest()
            clusterReq.predicate = NSPredicate(format: "clusterID == %@", clusterID)
            clusterReq.fetchLimit = 1
            guard let cluster = try context.fetch(clusterReq).first,
                  let repID = cluster.representativeLocalIdentifier,
                  !repID.isEmpty else { return nil }
            // 再取代表照片中属于该人物的人脸框（一张照片同一人可能有多条记录，取第一条）。
            let faceReq: NSFetchRequest<FaceRecord> = FaceRecord.fetchRequest()
            faceReq.predicate = NSPredicate(format: "personClusterID == %@ AND localIdentifier == %@",
                                             clusterID, repID)
            faceReq.fetchLimit = 1
            guard let fr = try context.fetch(faceReq).first else { return nil }
            return CGRect(x: fr.bboxX, y: fr.bboxY, width: fr.bboxW, height: fr.bboxH)
        }) ?? nil
    }

    // MARK: - 内部

    private func mutateCluster(_ clusterID: String,
                               _ block: @escaping (PersonCluster) -> Void) async throws {
        try await controller.performBackgroundTask { context in
            let req: NSFetchRequest<PersonCluster> = PersonCluster.fetchRequest()
            req.predicate = NSPredicate(format: "clusterID == %@", clusterID)
            req.fetchLimit = 1
            if let cluster = try context.fetch(req).first {
                block(cluster)
            }
        }
    }
}

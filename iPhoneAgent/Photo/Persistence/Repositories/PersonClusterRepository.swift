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
}

struct CoreDataPersonClusterRepository: PersonClusterRepository {

    let controller: PersistenceController

    func listClusters() async -> [PersonClusterValue] {
        (try? await controller.performBackgroundRead { context in
            let req: NSFetchRequest<PersonCluster> = PersonCluster.fetchRequest()
            let all = try context.fetch(req)
            return all.map { cluster in
                let count = (cluster.faces as? Set<FaceRecord>)?.count ?? 0
                return PersonClusterValue(
                    clusterID: cluster.clusterID,
                    displayName: cluster.displayName,
                    representativeLocalIdentifier: cluster.representativeLocalIdentifier,
                    memberCount: count,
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
            return clusters
                .map { cluster in
                    let count = (cluster.faces as? Set<FaceRecord>)?.count ?? 0
                    return PersonClusterValue(
                        clusterID: cluster.clusterID,
                        displayName: cluster.displayName,
                        representativeLocalIdentifier: cluster.representativeLocalIdentifier,
                        memberCount: count,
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
            // 清空旧分组（FaceRecord 因 Nullify 规则保留）。
            let oldReq: NSFetchRequest<PersonCluster> = PersonCluster.fetchRequest()
            for c in try context.fetch(oldReq) { context.delete(c) }

            for result in results {
                let uniqueMembers = Array(Set(result.memberLocalIdentifiers))
                let cluster = PersonCluster(context: context)
                cluster.clusterID = result.clusterID
                cluster.representativeLocalIdentifier = result.representativeLocalIdentifier
                cluster.isPinned = false
                cluster.createdAt = Date()
                cluster.updatedAt = Date()

                let faceReq: NSFetchRequest<FaceRecord> = FaceRecord.fetchRequest()
                faceReq.predicate = NSPredicate(format: "localIdentifier IN %@", uniqueMembers)
                let faces = try context.fetch(faceReq)
                for fr in faces {
                    fr.personClusterID = result.clusterID
                    fr.person = cluster
                }
            }
        }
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

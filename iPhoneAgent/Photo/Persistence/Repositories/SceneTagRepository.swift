// SceneTagRepository.swift
// 场景标签分组的持久化与查询。

import CoreData
import Foundation

protocol SceneTagRepository {
    /// 所有场景标签（按成员数降序）。
    func listTags() async -> [SceneTagValue]
    /// 某标签下的照片 localIdentifier。
    func photos(forTag tagID: String) async -> [String]
    /// 按标签模糊搜索。
    func search(_ query: String) async -> [SceneTagValue]
    /// 用场景分组结果整体替换（重聚类/重新分析时调用）。
    func storeSceneTags(_ results: [SceneGroupResult]) async throws
}

struct CoreDataSceneTagRepository: SceneTagRepository {

    let controller: PersistenceController

    func listTags() async -> [SceneTagValue] {
        (try? await controller.performBackgroundRead { context in
            let req: NSFetchRequest<SceneTag> = SceneTag.fetchRequest()
            let all = try context.fetch(req)
            return all.map { tag in
                let count = (tag.photos as? Set<PhotoAnalysis>)?.count ?? 0
                return SceneTagValue(tagID: tag.tagID, label: tag.label, memberCount: count)
            }.sorted { $0.memberCount > $1.memberCount }
        }) ?? []
    }

    func photos(forTag tagID: String) async -> [String] {
        (try? await controller.performBackgroundRead { context in
            let req: NSFetchRequest<SceneTag> = SceneTag.fetchRequest()
            req.predicate = NSPredicate(format: "tagID == %@", tagID)
            req.fetchLimit = 1
            guard let tag = try context.fetch(req).first else { return [] }
            return (tag.photos as? Set<PhotoAnalysis>)?.compactMap { $0.localIdentifier } ?? []
        }) ?? []
    }

    func search(_ query: String) async -> [SceneTagValue] {
        (try? await controller.performBackgroundRead { context in
            let req: NSFetchRequest<SceneTag> = SceneTag.fetchRequest()
            if !query.isEmpty {
                req.predicate = NSPredicate(format: "label CONTAINS[cd] %@", query)
            }
            let all = try context.fetch(req)
            return all.map { tag in
                let count = (tag.photos as? Set<PhotoAnalysis>)?.count ?? 0
                return SceneTagValue(tagID: tag.tagID, label: tag.label, memberCount: count)
            }.sorted { $0.memberCount > $1.memberCount }
        }) ?? []
    }

    func storeSceneTags(_ results: [SceneGroupResult]) async throws {
        try await controller.performBackgroundTask { context in
            let oldReq: NSFetchRequest<SceneTag> = SceneTag.fetchRequest()
            for t in try context.fetch(oldReq) { context.delete(t) }

            for result in results {
                let tag = SceneTag(context: context)
                tag.tagID = result.tagID
                tag.label = result.label
                let photoReq: NSFetchRequest<PhotoAnalysis> = PhotoAnalysis.fetchRequest()
                photoReq.predicate = NSPredicate(format: "localIdentifier IN %@", result.memberLocalIdentifiers)
                let photos = try context.fetch(photoReq)
                for p in photos { tag.addToPhotos(p) }
            }
        }
    }
}

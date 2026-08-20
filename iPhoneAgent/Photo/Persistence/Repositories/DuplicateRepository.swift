// DuplicateRepository.swift
// 重复/相似分组的持久化。删除分组仅移除记录；实际删除照片由视图层经 PhotoLibraryManager 完成。

import CoreData
import Foundation

protocol DuplicateRepository {
    /// 所有重复/相似分组。
    func listGroups() async -> [DuplicateGroupValue]
    /// 移除某个分组记录（不影响照片本身）。
    func delete(groupID: String) async throws
    /// 用检测结果整体替换。
    func storeGroups(_ results: [DuplicateGroupResult]) async throws
}

struct CoreDataDuplicateRepository: DuplicateRepository {

    let controller: PersistenceController

    func listGroups() async -> [DuplicateGroupValue] {
        (try? await controller.performBackgroundRead { context in
            let req: NSFetchRequest<DuplicateGroup> = DuplicateGroup.fetchRequest()
            let all = try context.fetch(req)
            return all.map { group in
                let members = (group.members as? Set<PhotoAnalysis>)?.compactMap { $0.localIdentifier } ?? []
                return DuplicateGroupValue(
                    groupID: group.groupID,
                    suggestedKeepLocalIdentifier: group.suggestedKeepLocalIdentifier,
                    memberLocalIdentifiers: members
                )
            }.sorted { $0.memberLocalIdentifiers.count > $1.memberLocalIdentifiers.count }
        }) ?? []
    }

    func delete(groupID: String) async throws {
        try await controller.performBackgroundTask { context in
            let req: NSFetchRequest<DuplicateGroup> = DuplicateGroup.fetchRequest()
            req.predicate = NSPredicate(format: "groupID == %@", groupID)
            req.fetchLimit = 1
            if let group = try context.fetch(req).first { context.delete(group) }
        }
    }

    func storeGroups(_ results: [DuplicateGroupResult]) async throws {
        try await controller.performBackgroundTask { context in
            let oldReq: NSFetchRequest<DuplicateGroup> = DuplicateGroup.fetchRequest()
            for g in try context.fetch(oldReq) { context.delete(g) }

            for result in results {
                let group = DuplicateGroup(context: context)
                group.groupID = result.groupID
                group.suggestedKeepLocalIdentifier = result.suggestedKeepLocalIdentifier
                let photoReq: NSFetchRequest<PhotoAnalysis> = PhotoAnalysis.fetchRequest()
                photoReq.predicate = NSPredicate(format: "localIdentifier IN %@", result.memberLocalIdentifiers)
                let photos = try context.fetch(photoReq)
                for p in photos { group.addToMembers(p) }
            }
        }
    }
}

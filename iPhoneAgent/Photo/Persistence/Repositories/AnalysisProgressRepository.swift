// AnalysisProgressRepository.swift
// 分析进度的持久化（单例记录），支持断点续算。

import CoreData
import Foundation

private let ProgressSingletonID = "singleton"

protocol AnalysisProgressRepository {
    func load() async -> AnalysisProgressValue
    func save(_ value: AnalysisProgressValue) async throws
}

struct CoreDataAnalysisProgressRepository: AnalysisProgressRepository {

    let controller: PersistenceController

    func load() async -> AnalysisProgressValue {
        (try? await controller.performBackgroundRead { context in
            let req: NSFetchRequest<AnalysisProgress> = AnalysisProgress.fetchRequest()
            req.predicate = NSPredicate(format: "singletonID == %@", ProgressSingletonID)
            req.fetchLimit = 1
            if let p = try context.fetch(req).first {
                return Self.map(p)
            }
            return AnalysisProgressValue(
                singletonID: ProgressSingletonID, totalCount: 0, processedCount: 0,
                status: .idle, lastProcessedLocalIdentifier: nil, faceThresholdSnapshot: 0.65
            )
        }) ?? AnalysisProgressValue(
            singletonID: ProgressSingletonID, totalCount: 0, processedCount: 0,
            status: .idle, lastProcessedLocalIdentifier: nil, faceThresholdSnapshot: 0.65
        )
    }

    func save(_ value: AnalysisProgressValue) async throws {
        try await controller.performBackgroundTask { context in
            let req: NSFetchRequest<AnalysisProgress> = AnalysisProgress.fetchRequest()
            req.predicate = NSPredicate(format: "singletonID == %@", ProgressSingletonID)
            req.fetchLimit = 1
            let p: AnalysisProgress
            if let existing = try context.fetch(req).first {
                p = existing
            } else {
                p = AnalysisProgress(context: context)
                p.singletonID = ProgressSingletonID
            }
            p.totalCount = Int32(value.totalCount)
            p.processedCount = Int32(value.processedCount)
            p.status = value.status.rawValue
            p.lastProcessedLocalIdentifier = value.lastProcessedLocalIdentifier
            p.faceThresholdSnapshot = value.faceThresholdSnapshot
            p.updatedAt = Date()
            if p.startedAt == nil { p.startedAt = Date() }
        }
    }

    private static func map(_ p: AnalysisProgress) -> AnalysisProgressValue {
        AnalysisProgressValue(
            singletonID: p.singletonID,
            totalCount: Int(p.totalCount),
            processedCount: Int(p.processedCount),
            status: AnalysisStatus(rawValue: p.status ?? "idle") ?? .idle,
            lastProcessedLocalIdentifier: p.lastProcessedLocalIdentifier,
            faceThresholdSnapshot: p.faceThresholdSnapshot
        )
    }
}

// AnalysisModels.swift
// 面向 SwiftUI 的值类型，由 CoreData 实体映射而来。视图层只消费这些值类型，不直接接触 NSManagedObject。

import Foundation
import CoreData

/// 照片本地标识（= PHAsset.localIdentifier）。
typealias PhotoLocalID = String

/// 单张照片的分析结果（值类型）。
struct PhotoAnalysisValue: Identifiable {
    let id: PhotoLocalID
    let analysisVersion: Int
    let featurePrintData: Data?
    let faceEmbeddingData: Data?
    let clipEmbeddingData: Data?
    let perceptualHash: String?
    let detectedFaceCount: Int
    let isAnalyzed: Bool
    let analyzedAt: Date?
    let duplicateGroupID: String?
    /// 该照片命中的场景标签（来自 SceneTag 关系）。
    let sceneLabels: [String]
}

/// 单张人脸记录（值类型）。
struct FaceRecordValue: Identifiable {
    let id: String
    let localIdentifier: PhotoLocalID
    let boundingBox: CGRect
    let embedding: FaceEmbedding
    let personClusterID: String?
}

/// 人物组（值类型）。
struct PersonClusterValue: Identifiable, Hashable {
    let clusterID: String
    let displayName: String?
    let representativeLocalIdentifier: PhotoLocalID?
    let memberCount: Int
    let isPinned: Bool

    var id: String { clusterID }
}

/// 场景标签分组（值类型）。
struct SceneTagValue: Identifiable, Hashable {
    let tagID: String
    let label: String
    let memberCount: Int

    var id: String { tagID }
}

/// 重复/相似分组（值类型）。
struct DuplicateGroupValue: Identifiable {
    let groupID: String
    let suggestedKeepLocalIdentifier: PhotoLocalID?
    let memberLocalIdentifiers: [PhotoLocalID]

    var id: String { groupID }
}

/// 分析进度（值类型）。
struct AnalysisProgressValue: Identifiable {
    let singletonID: String
    let totalCount: Int
    var processedCount: Int
    var status: AnalysisStatus
    var lastProcessedLocalIdentifier: PhotoLocalID?
    let faceThresholdSnapshot: Double

    var id: String { singletonID }

    var fraction: Double {
        guard totalCount > 0 else { return 0 }
        return min(1.0, Double(processedCount) / Double(totalCount))
    }
}

/// 分析状态。
enum AnalysisStatus: String, Codable {
    case idle
    case running
    case paused
    case completed
}

// SceneGrouper.swift
// 场景视觉聚类：基于 FeaturePrint（Vision 整图特征指纹）的余弦相似度，
// 复用 KNN 图 + 社区发现 + 平均连接 HAC 算法（与人脸聚类同构），把「视觉相似的照片」归为一组。
//
// 参考工程用 CLIP 视觉特征做场景聚类；本工程用 Vision FeaturePrint（2048 维）作为等价的视觉特征。
// 相比原来「按启发式标签字符串分组」，视觉聚类能捕捉真正的「同一场景/同一事件」。

import Foundation

/// 单张照片的场景标签输入（用于按标签分组）。
struct SceneGroupInput {
    let localIdentifier: String
    let labels: [String]
}

/// 单张照片的视觉特征输入（用于场景聚类）。
struct FeaturePrintClusterInput {
    let localIdentifier: String
    let featurePrint: FeaturePrint
}

/// 一个场景分组结果。
struct SceneGroupResult {
    let tagID: String
    let label: String
    let memberLocalIdentifiers: [String]
}

struct SceneGrouper {

    /// 场景聚类配置：相似度阈值高于人脸（同场景照片视觉上非常接近）。
    private let config: FaceClusteringConfig

    init(config: FaceClusteringConfig? = nil) {
        // 场景阈值：KNN 连边 0.82（视觉很相似），HAC 合并 0.55，最小簇规模 2（单照不成场景）。
        self.config = config ?? FaceClusteringConfig(
            embeddingThreshold: 0.82,
            hacThreshold: 0.55,
            hacPercent: 0.8,
            minClusterSize: 2,
            topKNeighborScale: 0.02,
            topKNeighborBase: 5,
            topKNeighborCap: 80
        )
    }

    /// 按视觉相似度聚类场景。
    /// - Parameter items: 每张照片的 FeaturePrint。
    /// - Returns: 场景分组（按成员数降序，组内按到质心距离升序）。
    func group(_ items: [FeaturePrintClusterInput]) -> [SceneGroupResult] {
        guard !items.isEmpty else { return [] }
        let embeddings = items.map { $0.featurePrint.vector }
        let clusters = FaceClusteringAlgorithm.cluster(embeddings: embeddings, config: config)
        return clusters.enumerated().map { (idx, indices) in
            let ordered = indices.map { items[$0].localIdentifier }
            return SceneGroupResult(
                tagID: "scene-\(idx)",
                label: "场景 \(idx + 1)",
                memberLocalIdentifiers: ordered
            )
        }
    }

    /// 兼容旧接口：按标签字符串分组（保留供已有调用方使用）。
    func groupByLabels(_ items: [SceneGroupInput]) -> [SceneGroupResult] {
        var buckets: [String: [String]] = [:]
        for item in items {
            let unique = Set(item.labels).filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            for label in unique {
                buckets[label, default: []].append(item.localIdentifier)
            }
        }
        return buckets.map { (label, members) in
            SceneGroupResult(tagID: "scene-\(label)", label: label, memberLocalIdentifiers: members)
        }.sorted { $0.memberLocalIdentifiers.count > $1.memberLocalIdentifiers.count }
    }

    /// 标签 -> 稳定 tagID（同一标签恒定对应同一分组）。
    static func tagID(for label: String) -> String {
        "scene-\(label)"
    }
}

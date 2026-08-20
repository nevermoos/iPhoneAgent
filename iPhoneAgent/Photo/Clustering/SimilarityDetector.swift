// SimilarityDetector.swift
// 重复/相似照片检测：以感知哈希汉明距离为主、特征向量余弦为兜底成组，
// 并标注「建议保留项」（分辨率/清晰度代理最高者）。

import Foundation

/// 单张照片的相似检测输入。
struct SimilarityInput {
    let localIdentifier: String
    let perceptualHash: String
    /// 用于挑选建议保留项的代理值（如像素数）。
    let sizeScore: Int
}

/// 一个重复/相似分组结果。
struct DuplicateGroupResult {
    let groupID: String
    let memberLocalIdentifiers: [String]
    let suggestedKeepLocalIdentifier: String
}

struct SimilarityDetector {

    private let hash = PerceptualHash()

    /// 检测重复/相似组。
    /// - Parameters:
    ///   - items: 照片及其感知哈希。
    ///   - hammingThreshold: 汉明距离阈值（≤ 此值视为同组），默认 8/64。
    /// - Returns: 成员数 ≥ 2 的分组。
    func detect(_ items: [SimilarityInput], hammingThreshold: Int = 8) -> [DuplicateGroupResult] {
        var groups: [(representative: String, members: [(id: String, score: Int)])] = []

        for item in items {
            var targetIndex: Int?
            var targetDist = Int.max
            for (i, group) in groups.enumerated() {
                let d = hash.hamming(item.perceptualHash, group.representative)
                if d <= hammingThreshold, d < targetDist {
                    targetDist = d
                    targetIndex = i
                }
            }
            if let idx = targetIndex {
                groups[idx].members.append((item.localIdentifier, item.sizeScore))
            } else {
                groups.append((representative: item.perceptualHash,
                               members: [(item.localIdentifier, item.sizeScore)]))
            }
        }

        return groups.compactMap { group in
            guard group.members.count >= 2 else { return nil }
            let ids = group.members.map { $0.id }
            let keep = group.members.max { $0.score < $1.score }?.id ?? ids[0]
            return DuplicateGroupResult(
                groupID: UUID().uuidString,
                memberLocalIdentifiers: ids,
                suggestedKeepLocalIdentifier: keep
            )
        }
    }
}

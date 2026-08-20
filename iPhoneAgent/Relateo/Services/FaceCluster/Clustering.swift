// Clustering.swift
// 人脸聚类：纯 Swift 实现（不依赖 C++ InfoMap 库）。
//
// 设计对齐 photo-manager / 参考工程 GYFaceImageCluster 的「两阶段」思路，
// 但用纯 Swift 的平均链接层次聚类复现同等阈值语义，避免引入重型 C++ 依赖。
// 聚类质量主要由 ArcFace 512 维真实 embedding（MBFFaceRecognizer）决定，
// 此处算法负责把高质量 embedding 划成稳定的人物簇。
//
// 两阶段：
//   1. 贪心单遍指派：对每个 embedding，若与某已有簇质心余弦 ≥ embeddingThreshold 则并入并更新质心，否则新建一簇；
//   2. 簇间合并：反复合并质心余弦 ≥ groupMergeThreshold 的簇对，直到无更多合并。
// L2 归一化后，余弦相似度即点积（质心为成员向量均值，非归一化，比较时归一化）。

import Foundation

/// 人脸聚类算法配置。
///
/// 阈值基于 L2 归一化的 ArcFace 512 维向量余弦相似度。
/// 同一人的余弦通常 > 0.45，不同人 < 0.35；以下默认值在「个人相册」场景下经验较稳。
public struct RelateoFaceClusteringConfig: Sendable {

    /// 第一阶段：并入已有簇所需的最小余弦相似度。
    public var embeddingThreshold: Float

    /// 第二阶段：簇间合并所需的最小质心余弦相似度。
    public var groupMergeThreshold: Float

    /// 最终保留的最小簇规模。小于该值的簇会被丢弃。
    /// 个人相册场景设为 1（不丢弃任何已检测到的人脸，避免遗漏人物）。
    public var minClusterSize: Int

    public init(
        embeddingThreshold: Float = 0.45,
        groupMergeThreshold: Float = 0.40,
        minClusterSize: Int = 1
    ) {
        self.embeddingThreshold = embeddingThreshold
        self.groupMergeThreshold = groupMergeThreshold
        self.minClusterSize = minClusterSize
    }

    /// 个人相册默认配置。
    public static let `default` = RelateoFaceClusteringConfig()
}

/// 纯 Swift 人脸聚类算法。
enum RelateoFaceClusteringAlgorithm {

    /// 执行聚类。
    /// - Parameters:
    ///   - embeddings: 每个人脸的向量（函数内会做 L2 归一化，调用方无需预先归一化）。
    ///   - config: 算法配置。
    /// - Returns: 聚类结果，每个元素是同一簇内的人脸下标数组；数组已按到簇质心距离升序排列（首位即代表样本）。
    ///            规模 < minClusterSize 的簇不会出现在此结果中。
    static func cluster(embeddings: [[Float]], config: RelateoFaceClusteringConfig) -> [[Int]] {
        let n = embeddings.count
        guard n > 0 else { return [] }

        let dim = embeddings.first?.count ?? 0
        guard dim > 0 else { return (0..<n).map { [$0] } }

        let normalized = embeddings.map { l2Normalize($0) }

        // —— 阶段 1：贪心单遍指派 ——
        // clusters[i].sum = 成员归一化向量的逐元素和（未归一化的质心）。
        var clusters: [(members: [Int], sum: [Float])] = []
        for i in 0..<n {
            var best = -1
            var bestSim = config.embeddingThreshold
            for ci in clusters.indices {
                // normalized[i] 已单位化；质心 sum 未归一化。
                // 余弦 = dot(unit, sum) / |sum|（|unit| = 1）。
                let sim = cosineUnit(normalized[i], clusters[ci].sum)
                if sim > bestSim {
                    bestSim = sim
                    best = ci
                }
            }
            if best >= 0 {
                clusters[best].members.append(i)
                for k in 0..<dim { clusters[best].sum[k] += normalized[i][k] }
            } else {
                clusters.append((members: [i], sum: normalized[i]))
            }
        }

        // —— 阶段 2：簇间合并（贪心最大相似度对，反复直到无合并）——
        var merged = clusters
        var didMerge = true
        while didMerge {
            didMerge = false
            var bestA = -1
            var bestB = -1
            var bestSim = config.groupMergeThreshold
            for a in 0..<merged.count where !merged[a].members.isEmpty {
                let ca = l2Normalize(merged[a].sum)
                for b in (a + 1)..<merged.count where !merged[b].members.isEmpty {
                    let cb = l2Normalize(merged[b].sum)
                    let sim = dot(ca, cb)  // 两者均单位化 → 余弦
                    if sim > bestSim {
                        bestSim = sim
                        bestA = a
                        bestB = b
                    }
                }
            }
            if bestA >= 0 && bestB >= 0 {
                for k in 0..<dim { merged[bestA].sum[k] += merged[bestB].sum[k] }
                merged[bestA].members.append(contentsOf: merged[bestB].members)
                merged[bestB].members = []  // 标记为已移除
                didMerge = true
            }
        }

        var groups = merged
            .filter { !$0.members.isEmpty }
            .map { $0.members }

        // —— 过滤最小簇规模 ——
        if config.minClusterSize > 1 {
            groups = groups.filter { $0.count >= config.minClusterSize }
        }

        // —— 按规模降序 ——
        groups.sort { $0.count > $1.count }

        // —— 簇内按到质心距离升序（首位 = 代表样本）——
        return groups.map { orderByCentroid($0, data: normalized) }
    }

    // MARK: - 向量工具

    /// L2 归一化。
    static func l2Normalize(_ v: [Float]) -> [Float] {
        var sum: Float = 0
        for x in v { sum += x * x }
        let norm = sqrt(sum)
        guard norm > 0 else { return v }
        return v.map { $0 / norm }
    }

    /// 点积。
    static func dot(_ a: [Float], _ b: [Float]) -> Float {
        var s: Float = 0
        for i in 0..<a.count { s += a[i] * b[i] }
        return s
    }

    /// unit 已归一化、other 未归一化时的余弦相似度 = dot(unit, other) / |other|。
    static func cosineUnit(_ unit: [Float], _ other: [Float]) -> Float {
        var d: Float = 0
        var n: Float = 0
        for i in 0..<unit.count {
            d += unit[i] * other[i]
            n += other[i] * other[i]
        }
        return n > 0 ? d / sqrt(n) : 0
    }

    /// 平方欧氏距离。
    static func squaredDistance(_ a: [Float], _ b: [Float]) -> Float {
        var s: Float = 0
        for i in 0..<a.count {
            let d = a[i] - b[i]
            s += d * d
        }
        return s
    }

    // MARK: - 簇内排序

    /// 将簇内人脸按下标到质心（成员向量均值，非归一化）的欧氏距离升序排列，
    /// 首位为最有代表性的样本。与参考工程 sortClustersBySquaredDistance 一致。
    static func orderByCentroid(_ indices: [Int], data: [[Float]]) -> [Int] {
        guard !indices.isEmpty else { return indices }
        let dim = data.first?.count ?? 0
        var sum = [Float](repeating: 0, count: dim)
        for idx in indices {
            let v = data[idx]
            for k in 0..<dim { sum[k] += v[k] }
        }
        return indices.sorted {
            squaredDistance(data[$0], sum) < squaredDistance(data[$1], sum)
        }
    }
}

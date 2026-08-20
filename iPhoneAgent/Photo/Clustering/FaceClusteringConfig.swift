import Foundation

/// 人脸聚类算法配置。
///
/// 阈值与参数的命名/取值对齐参考工程 `GYFaceImageCluster` 的 `GYFaceImageClusterConfig`，
/// 是它「聚得准」的关键。大部分场景无需改动，仅 `minClusterSize` 可针对个人相册调小。
public struct FaceClusteringConfig {

    /// KNN 连边所用的余弦相似度阈值（参考 `embeddingThreshold` = 0.65）。
    /// 相似度 ≥ 该值才连边。越高越「紧」，越不容易把不同人串到一起。
    public var embeddingThreshold: Float

    /// HAC 平均连接合并阈值（参考 `hacThreshold` = 0.4）。
    /// 两簇的平均连接相似度 ≥ 该值才合并。越低越容易合并。
    public var hacThreshold: Float

    /// 平均连接中取 top 比例（参考 `hacPercent` = 0.8），
    /// 即两簇所有社区对质心余弦中保留最大的 80% 求均值，抑制离群点影响。
    public var hacPercent: Float

    /// 最终保留的最小簇规模（参考 `clusterNumThreshold` = 5）。
    /// 小于该规模的簇会被丢弃（与参考工程一致：少于 5 张的人脸不进入人物列表）。
    public var minClusterSize: Int

    /// 每个节点的 KNN 边数：`K = min(n * topKNeighborScale + topKNeighborBase, topKNeighborCap)`。
    public var topKNeighborScale: Float
    public var topKNeighborBase: Int
    public var topKNeighborCap: Int

    public init(
        embeddingThreshold: Float = 0.65,
        hacThreshold: Float = 0.4,
        hacPercent: Float = 0.8,
        minClusterSize: Int = 5,
        topKNeighborScale: Float = 0.01,
        topKNeighborBase: Int = 5,
        topKNeighborCap: Int = 100
    ) {
        self.embeddingThreshold = embeddingThreshold
        self.hacThreshold = hacThreshold
        self.hacPercent = hacPercent
        self.minClusterSize = minClusterSize
        self.topKNeighborScale = topKNeighborScale
        self.topKNeighborBase = topKNeighborBase
        self.topKNeighborCap = topKNeighborCap
    }

    /// 与参考工程一致的默认配置。
    public static let `default` = FaceClusteringConfig()
}

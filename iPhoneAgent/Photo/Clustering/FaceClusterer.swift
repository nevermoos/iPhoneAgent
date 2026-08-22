import Foundation

/// 单条待聚类人脸输入。
struct FaceClusterInput {
    let faceID: String
    let localIdentifier: String
    let embedding: FaceEmbedding
}

/// 聚类结果：一个人物组。
struct PersonClusterResult {
    let clusterID: String
    /// 成员照片 localIdentifier（已去重，语义 = 该人物出现的照片数）。
    let memberLocalIdentifiers: [String]
    /// 成员人脸记录 id（精确到每张脸，storeClusters 按此指派归属）。
    /// 必须保留：一张合影里多张脸分属不同人物，若只按 localIdentifier 回写，
    /// 会把照片里别人的脸也抢给当前簇，导致 memberCount 与共现关系统计错乱。
    let memberFaceIDs: [String]
    let representativeLocalIdentifier: String

    init(clusterID: String,
         memberLocalIdentifiers: [String],
         memberFaceIDs: [String] = [],
         representativeLocalIdentifier: String) {
        self.clusterID = clusterID
        self.memberLocalIdentifiers = memberLocalIdentifiers
        self.memberFaceIDs = memberFaceIDs
        self.representativeLocalIdentifier = representativeLocalIdentifier
    }
}

/// 人脸聚类入口。
///
/// 公开接口保持向后兼容（`AnalysisPipeline` 等无需改动），内部委托给
/// `FaceClusteringAlgorithm`——复用 `GYFaceImageCluster` 的
/// 「KNN 图 + 社区发现（Chinese Whispers）+ 平均连接 HAC」方案。
struct FaceClusterer {

    private let config: FaceClusteringConfig

    init(config: FaceClusteringConfig = .default) {
        self.config = config
    }

    /// 执行聚类。
    /// - Parameters:
    ///   - faces: 所有已提取 embedding 的人脸。
    ///   - threshold: KNN 连边所用的余弦相似度阈值（覆盖 `config.embeddingThreshold`）。
    ///                默认 0.65。
    /// - Returns: 人物组列表（按成员数降序，组内按到质心距离升序）。
    func cluster(_ faces: [FaceClusterInput], threshold: Double = 0.65) -> [PersonClusterResult] {
        guard !faces.isEmpty else { return [] }

        var cfg = config
        cfg.embeddingThreshold = Float(threshold)

        let embeddings = faces.map { $0.embedding.vector }
        let groups = FaceClusteringAlgorithm.cluster(embeddings: embeddings, config: cfg)

        return groups.map { indices in
            // indices 已按到质心距离升序，首位为最有代表性的照片
            let ordered = indices.map { faces[$0].localIdentifier }
            let representative = ordered.first ?? ""
            return PersonClusterResult(
                clusterID: UUID().uuidString,
                memberLocalIdentifiers: ordered,
                memberFaceIDs: indices.map { faces[$0].faceID },
                representativeLocalIdentifier: representative
            )
        }
    }
}

import Foundation
import CoreGraphics

/// 单张待聚类图片的输入。
struct RelateoFaceClusterInput {
    /// 资源标识（PHAsset.localIdentifier 或临时 id）。
    let identifier: String
    /// 图片（CGImage）。
    let image: CGImage
}

/// 一个聚类分组的结果。
struct FaceCluster: Hashable {
    /// 聚类唯一 id。
    let clusterId: UUID
    /// 代表头像（最清晰人脸裁切后的 JPEG 数据）。
    let representativeImageData: Data
    /// 该簇成员的资源标识集合。
    let memberAssetIdentifiers: [String]
    /// 用户后续为这簇命名的人脉名（编辑流程写入）。
    var assignedPersonName: String?
}

/// 人脸聚类服务协议。
///
/// 标记为 `Sendable`：实现为无状态服务，跨 `await` 边界传递不会引发数据竞争。
protocol FaceClusterService: Sendable {
    /// 对一批图片做人脸检测 + 特征向量聚类，返回聚类结果（每簇含代表头像）。
    /// - Parameter inputs: 待聚类的图片集合。
    func clusterFaces(_ inputs: [RelateoFaceClusterInput]) async throws -> [FaceCluster]

    /// 单图取人脸特征向量（供增量比对用）。
    func buildEmbedding(from image: CGImage) async throws -> [Float]?
}

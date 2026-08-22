// CLIPSceneClassifier.swift
// 基于 Chinese-CLIP 的零样本场景分类器。
//
// 用 Chinese-CLIP image embedding 与预计算的 60 个中文场景 tag 的 text embedding 对比，
// 取相似度 ≥ 阈值的所有 tag 作为多标签结果（一张照片可命中多个场景）。
//
// 与旧的 HeuristicSceneClassifier（基于图像统计的启发式分类）相比：
//   - HeuristicSceneClassifier：无模型兜底，标签固定为「人物/夜景/白天/室内/户外/风景/食物/文档」。
//   - CLIPSceneClassifier：真实 CLIP 中文语义理解，60 个细粒度标签，且能为语义搜索提供 embedding。
//
// MLModelProvider 在 Chinese-CLIP 可用时优先用 CLIPSceneClassifier，否则回退 HeuristicSceneClassifier。

import UIKit

/// 单条 CLIP 场景分类结果。
struct CLIPSceneClassification {
    let tagID: String
    let label: String
    let confidence: Float
}

/// CLIP 零样本场景分类器。
/// 用 Chinese-CLIP text encoder 一次批量预计算全部 tag embedding，image encoder 编码照片，对比取 top-K。
final class CLIPSceneClassifier: SceneClassifier {

    let isAvailable: Bool

    /// 预计算的 tag text embedding 数组（与 CLIPSceneTagCatalog.all 顺序一致）。
    private let tagEmbeddings: [CLIPEmbedding]
    /// 对应 tag 定义数组。
    private let tags: [CLIPSceneTag]
    /// image encoder（用于把 UIImage 编码为 CLIP embedding）。
    private let imageEncoder: ChineseCLIPImageEncoder
    /// 相似度阈值：≥ 此值才采纳为该照片的标签。
    /// Chinese-CLIP 图文余弦整体偏高，0.22 为零样本多标签的均衡经验值。
    private let confidenceThreshold: Float = 0.22

    /// 单张照片最多命中的标签数（避免一张图打满全部标签）。
    private let maxLabels = 6

    /// 尝试用 Chinese-CLIP 初始化；text encoder 或预计算失败返回 nil。
    init?() {
        guard let textEncoder = ChineseCLIPTextEncoder(),
              let imageEncoder = ChineseCLIPImageEncoder() else {
            return nil
        }

        let catalog = CLIPSceneTagCatalog.all
        // 一次批量编码全部 tag prompt（动态 batch 模型，60 条一次预测完成）。
        let embeddings = textEncoder.encodeBatchSync(catalog.map { $0.clipPrompt })
        guard embeddings.count == catalog.count,
              embeddings.allSatisfy({ $0 != nil }) else { return nil }

        self.tags = catalog
        self.tagEmbeddings = embeddings.map { $0! }
        self.imageEncoder = imageEncoder
        self.isAvailable = true
    }

    // MARK: - SceneClassifier

    /// 分类单张图，返回命中的场景标签（置信度 ≥ 阈值，最多 maxLabels 个）。
    func classify(_ image: UIImage) async throws -> [PhotoSceneClassification] {
        guard let imageEmb = await imageEncoder.encode(image) else { return [] }
        return classifyByEmbedding(imageEmb)
    }

    // MARK: - 供管线复用（已有 image embedding 时直接分类，避免重复编码）

    /// 给定已编码的 image embedding，返回命中的场景标签。
    /// - Parameter imageEmbedding: 照片的 CLIP image embedding。
    /// - Returns: 命中的场景标签列表（按置信度降序，最多 maxLabels 个）。
    func classifyByEmbedding(_ imageEmbedding: CLIPEmbedding) -> [PhotoSceneClassification] {
        var results: [(label: String, confidence: Float)] = []
        for (i, tag) in tags.enumerated() {
            let sim = imageEmbedding.cosine(to: tagEmbeddings[i])
            if sim >= confidenceThreshold {
                results.append((label: tag.label, confidence: sim))
            }
        }
        // 按置信度降序，取 top-K。
        results.sort { $0.confidence > $1.confidence }
        let top = Array(results.prefix(maxLabels))
        return top.map {
            PhotoSceneClassification(label: $0.label, confidence: $0.confidence)
        }
    }

    /// 把 PhotoSceneClassification 数组转为 label 数组（供 SceneTag 关系持久化用）。
    static func toLabels(_ classifications: [PhotoSceneClassification]) -> [String] {
        classifications.map { $0.label }
    }
}

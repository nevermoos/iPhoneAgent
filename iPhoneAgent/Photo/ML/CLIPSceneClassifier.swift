// CLIPSceneClassifier.swift
// 基于 MobileCLIP 的零样本场景分类器。
//
// 用 MobileCLIP image embedding 与预计算的 50 个场景 tag 的 text embedding 对比，
// 取相似度 ≥ 阈值的所有 tag 作为多标签结果（一张照片可命中多个场景）。
//
// 与旧的 HeuristicSceneClassifier（基于图像统计的启发式分类）相比：
//   - HeuristicSceneClassifier：无模型兜底，标签固定为「人物/夜景/白天/室内/户外/风景/食物/文档」。
//   - CLIPSceneClassifier：用真实 CLIP 语义理解，支持 50 个细粒度标签，且能为语义搜索提供 embedding。
//
// MLModelProvider 在 MobileCLIP 可用时优先用 CLIPSceneClassifier，否则回退 HeuristicSceneClassifier。

import UIKit

/// 单条 CLIP 场景分类结果。
struct CLIPSceneClassification {
    let tagID: String
    let label: String
    let confidence: Float
}

/// CLIP 零样本场景分类器。
/// 用 MobileCLIP text encoder 预计算 tag embedding，image encoder 编码照片，对比取 top-K。
final class CLIPSceneClassifier: SceneClassifier {

    let isAvailable: Bool

    /// 预计算的 tag text embedding 数组（与 CLIPSceneTagCatalog.all 顺序一致）。
    private let tagEmbeddings: [CLIPEmbedding]
    /// 对应 tag 定义数组。
    private let tags: [CLIPSceneTag]
    /// image encoder（用于把 UIImage 编码为 CLIP embedding）。
    private let imageEncoder: MobileCLIPImageEncoder
    /// 相似度阈值：≥ 此值才采纳为该照片的标签。
    /// CLIP 零样本分类经验值 0.18-0.25，过低会误标、过高会漏标。
    private let confidenceThreshold: Float = 0.2

    /// 单张照片最多命中的标签数（避免一张图打满全部标签）。
    private let maxLabels = 6

    /// 尝试用 MobileCLIP 初始化；text encoder 或预计算失败返回 nil。
    init?() {
        guard let textEncoder = MobileCLIPTextEncoder(),
              let imageEncoder = MobileCLIPImageEncoder() else {
            return nil
        }

        let catalog = CLIPSceneTagCatalog.all
        // 预计算 50 个 tag 的 text embedding（同步阻塞，仅启动时一次）。
        // 用 dispatchSemaphore 转同步等待；init 不是 async，但预计算量小（50 条文本）。
        var embeddings: [CLIPEmbedding] = []
        let group = DispatchGroup()
        let lock = NSLock()
        for tag in catalog {
            group.enter()
            Task {
                let emb = await textEncoder.encode(tag.clipPrompt)
                lock.lock()
                if let e = emb { embeddings.append(e) }
                lock.unlock()
                group.leave()
            }
        }
        group.wait()

        guard embeddings.count == catalog.count else { return nil }

        self.tags = catalog
        self.tagEmbeddings = embeddings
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
        var results: [PhotoSceneClassification] = []
        for (i, tag) in tags.enumerated() {
            let sim = imageEmbedding.cosine(to: tagEmbeddings[i])
            if sim >= confidenceThreshold {
                results.append(CLIPSceneClassification(
                    tagID: tag.id,
                    label: tag.label,
                    confidence: sim
                ))
            }
        }
        // 按置信度降序，取 top-K。
        results.sort { $0.confidence > $1.confidence }
        let top = Array(results.prefix(maxLabels))
        return top.map {
            PhotoSceneClassification(label: $0.label, confidence: $0.confidence)
        }
    }

    /// 把 CLIPSceneClassification 数组转为 label 数组（供 SceneTag 关系持久化用）。
    static func toLabels(_ classifications: [PhotoSceneClassification]) -> [String] {
        classifications.map { $0.label }
    }
}

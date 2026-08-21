// SemanticSearchService.swift
// 语义搜索服务：用户输入文本描述 → MobileCLIP text embedding → 与 Core Data 中所有照片
// CLIP image embedding 余弦对比 → 返回最相似的 top-N 张照片。
//
// 与传统关键词搜索的区别：CLIP 把文本和图像映射到同一语义空间，
// 即使照片没有人工打标签也能按语义匹配（如输入「黄昏的晚霞」能找到日落照片）。

import Foundation

/// 语义搜索结果（单张匹配照片）。
struct SemanticSearchResult: Identifiable {
    let localIdentifier: String
    let score: Float          // CLIP 余弦相似度，范围 [-1, 1]，越高越相似
    var id: String { localIdentifier }
}

/// 语义搜索服务。
final class SemanticSearchService {

    private let textEncoder: MobileCLIPTextEncoder?
    private let photoRepo: PhotoAnalysisRepository

    init(textEncoder: MobileCLIPTextEncoder?, photoRepo: PhotoAnalysisRepository) {
        self.textEncoder = textEncoder
        self.photoRepo = photoRepo
    }

    /// 是否可进行语义搜索（需要 MobileCLIP text encoder 可用 + 至少一张照片已分析 CLIP embedding）。
    var isAvailable: Bool { textEncoder != nil }

    /// 搜索与文本描述最相似的照片。
    /// - Parameters:
    ///   - query: 用户输入的文本描述（如「黄昏的晚霞」「海边日落」）。
    ///   - topK: 返回最相似的 N 张（默认 5）。
    /// - Returns: 按相似度降序排列的结果数组；MobileCLIP 不可用或无数据时返回空。
    func search(_ query: String, topK: Int = 5) async -> [SemanticSearchResult] {
        guard let encoder = textEncoder else { return [] }
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        // 1) 编码用户文本为 CLIP text embedding。
        guard let queryEmbedding = await encoder.encode(trimmed) else { return [] }

        // 2) 读取所有照片的 CLIP image embedding。
        let inputs = await photoRepo.fetchCLIPInputs()
        guard !inputs.isEmpty else { return [] }

        // 3) 计算余弦相似度并排序取 top-K。
        let scored = inputs.map { input in
            SemanticSearchResult(
                localIdentifier: input.localIdentifier,
                score: queryEmbedding.cosine(to: input.embedding)
            )
        }.sorted { $0.score > $1.score }

        return Array(scored.prefix(topK))
    }
}

// SemanticSearchService.swift
// 语义搜索服务：用户输入文本描述 → （中文先经 CLIPQueryTranslator 转英文 prompt）
// → MobileCLIP text embedding → 与 Core Data 中所有照片 CLIP image embedding 余弦对比
// → 返回最相似的 top-N 张照片。
//
// 重要：MobileCLIP 的 text encoder 是英文 BPE 词表，中文直接编码会得到无语义的
// 垃圾 embedding（结果完全随机）。因此中文查询必须先经词典桥接为英文 prompt。
// 英文查询直接编码（CLIP 原生支持英文）。

import Foundation

/// 语义搜索结果（单张匹配照片）。
struct SemanticSearchResult: Identifiable {
    let localIdentifier: String
    let score: Float          // CLIP 余弦相似度，范围 [-1, 1]，越高越相似
    var id: String { localIdentifier }
}

/// 一次搜索的完整产出（结果 + 翻译说明，供 UI 展示「已理解为 …」）。
struct SemanticSearchOutcome {
    let results: [SemanticSearchResult]
    /// 中文查询命中词典后对应的中文标签（空 = 英文直查）。
    let matchedLabels: [String]
    /// 实际编码的英文 prompt（多路融合时多个）。
    let prompts: [String]
    /// 中文查询但词典未命中（UI 提示换关键词）。
    let translationMissed: Bool
}

/// 语义搜索服务。
final class SemanticSearchService {

    private let textEncoder: MobileCLIPTextEncoder?
    private let photoRepo: PhotoAnalysisRepository

    init(textEncoder: MobileCLIPTextEncoder?, photoRepo: PhotoAnalysisRepository) {
        self.textEncoder = textEncoder
        self.photoRepo = photoRepo
    }

    /// 是否可进行语义搜索（需要 MobileCLIP text encoder 可用）。
    var isAvailable: Bool { textEncoder != nil }

    /// 搜索与文本描述最相似的照片。
    /// - Parameters:
    ///   - query: 用户输入的文本描述（如「黄昏的晚霞」「海边日落」）。
    ///   - topK: 返回最相似的 N 张（默认 5）。
    /// - Returns: 搜索结果 + 翻译说明。
    func search(_ query: String, topK: Int = 5) async -> SemanticSearchOutcome {
        let empty = SemanticSearchOutcome(results: [], matchedLabels: [], prompts: [], translationMissed: false)
        guard let encoder = textEncoder else { return empty }
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return empty }

        // 1) 翻译：中文 → 英文 prompt（词典桥接）；英文直接用。
        let translation = CLIPQueryTranslator.translate(trimmed)
        if translation.prompts.isEmpty {
            // 中文查询词典未命中：明确告知而不是返回随机结果。
            return SemanticSearchOutcome(results: [], matchedLabels: [], prompts: [], translationMissed: true)
        }

        // 2) 多路 prompt 各自编码为 CLIP text embedding。
        var queryEmbeddings: [CLIPEmbedding] = []
        for prompt in translation.prompts {
            if let emb = await encoder.encode(prompt) {
                queryEmbeddings.append(emb)
            }
        }
        guard !queryEmbeddings.isEmpty else { return empty }

        // 3) 读取所有照片的 CLIP image embedding。
        let inputs = await photoRepo.fetchCLIPInputs()
        guard !inputs.isEmpty else { return empty }

        // 4) 多路打分融合：每张照片取各路 prompt 的最高相似度，排序取 top-K。
        let scored = inputs.map { input -> SemanticSearchResult in
            var best: Float = -2
            for qe in queryEmbeddings {
                let s = qe.cosine(to: input.embedding)
                if s > best { best = s }
            }
            return SemanticSearchResult(localIdentifier: input.localIdentifier, score: best)
        }.sorted { $0.score > $1.score }

        return SemanticSearchOutcome(
            results: Array(scored.prefix(topK)),
            matchedLabels: translation.matchedLabels,
            prompts: translation.prompts,
            translationMissed: false
        )
    }
}

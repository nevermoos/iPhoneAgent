// SemanticSearchService.swift
// 语义搜索服务：用户输入中文（或任意语言）文本描述 → Chinese-CLIP text embedding
// → 与 Core Data 中所有照片 CLIP image embedding 余弦对比 → 返回最相似的 top-N 张照片。
//
// Chinese-CLIP 的 text encoder 原生支持中文（2 亿中文图文对训练），
// 不再需要旧的「中文→英文词典桥接」——任意中文描述（包括词典未收录的新词）都能直接编码。
//
// 多路 prompt 融合：同时编码「原始查询」与「一张{查询}的照片」模板变体，
// 每张照片取各路 prompt 的最高相似度（CLIP 对 prompt 措辞敏感，双路融合更稳）。

import Foundation

/// 语义搜索结果（单张匹配照片）。
struct SemanticSearchResult: Identifiable {
    let localIdentifier: String
    let score: Float          // CLIP 余弦相似度，范围 [-1, 1]，越高越相似
    var id: String { localIdentifier }
}

/// 一次搜索的完整产出。
struct SemanticSearchOutcome {
    let results: [SemanticSearchResult]
    /// 实际编码的 prompt（供 UI 展示理解口径）。
    let prompts: [String]
    /// 兼容旧 UI：中文原生编码后不再存在「词典未命中」，恒为 false。
    let translationMissed: Bool
}

/// 语义搜索服务。
final class SemanticSearchService {

    private let textEncoder: ChineseCLIPTextEncoder?
    private let photoRepo: PhotoAnalysisRepository

    init(textEncoder: ChineseCLIPTextEncoder?, photoRepo: PhotoAnalysisRepository) {
        self.textEncoder = textEncoder
        self.photoRepo = photoRepo
    }

    /// 是否可进行语义搜索（需要 Chinese-CLIP text encoder 可用）。
    var isAvailable: Bool { textEncoder != nil }

    /// 搜索与文本描述最相似的照片。
    /// - Parameters:
    ///   - query: 用户输入的文本描述（如「黄昏的晚霞」「海边日落」「猫咪趴在沙发上」）。
    ///   - topK: 返回最相似的 N 张（默认 5）。
    /// - Returns: 搜索结果。
    func search(_ query: String, topK: Int = 5) async -> SemanticSearchOutcome {
        let empty = SemanticSearchOutcome(results: [], prompts: [], translationMissed: false)
        guard let encoder = textEncoder else { return empty }
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return empty }

        // 1) 构造多路 prompt：原始查询 + 模板变体，去重。
        var prompts = [trimmed]
        let templated = "一张\(trimmed)的照片"
        if templated != trimmed { prompts.append(templated) }

        // 2) 一次批量编码为 Chinese-CLIP text embedding。
        let embeddings = await encoder.encodeBatch(prompts).compactMap { $0 }
        guard !embeddings.isEmpty else { return empty }

        // 3) 读取所有照片的 CLIP image embedding。
        let inputs = await photoRepo.fetchCLIPInputs()
        guard !inputs.isEmpty else { return empty }

        // 4) 多路打分融合：每张照片取各路 prompt 的最高相似度，排序取 top-K。
        let scored = inputs.map { input -> SemanticSearchResult in
            var best: Float = -2
            for qe in embeddings {
                let s = qe.cosine(to: input.embedding)
                if s > best { best = s }
            }
            return SemanticSearchResult(localIdentifier: input.localIdentifier, score: best)
        }.sorted { $0.score > $1.score }

        return SemanticSearchOutcome(
            results: Array(scored.prefix(topK)),
            prompts: prompts,
            translationMissed: false
        )
    }
}

// iPhoneAgent · Model Layer
// 静态模型目录（离线优先，首次可联网校验）。
//
// 关键修复：每个目录项内嵌「预期文件清单」(expectedFiles) —— 直接来自
// hf-mirror / huggingface 的真实 tree API，用于：
//   1) 网络获取文件清单失败时（mirror 超时/HF API 升级/区域限流）兜底；
//   2) 阻止「下载只下一个孤零零的 model.safetensors 就显示完成」的根因 bug
//      （之前用户报「MLX 模型加载失败：config.json couldn't be opened」正是这一支带来的）。
// 预期清单只承担「完整性约束」，不参与下载实际路径（仍由 URLSession 走 resolve/main）。

import Foundation

enum ModelCatalog {
    /// 国内可访问的 HuggingFace 镜像（默认下载源）；
    /// huggingface.co 作为海外兜底，仅当镜像不可用时回退。
    static let primaryHost = "https://hf-mirror.com"
    static let fallbackHost = "https://huggingface.co"

    static let gemmaCollectionURL = URL(string: "\(primaryHost)/collections/google/gemma-4")!
    static let qwenCollectionURL = URL(string: "\(primaryHost)/Qwen")!

    // MARK: - Google Gemma
    static let gemmaModels: [ModelCatalogItem] = [e2b, e4b]

    static let e2b = ModelCatalogItem(
        id: "gemma-4-e2b-4bit",
        provider: .gemma,
        displayName: "Gemma 4 E2B",
        repo: "mlx-community/gemma-4-e2b-4bit",
        quantization: "4-bit MLX",
        sizeBytes: 3_633_289_214,
        minDeviceNote: "手机最适配 · 2B 有效参数",
        repoURL: URL(string: "\(primaryHost)/mlx-community/gemma-4-e2b-4bit")!,
        collectionURL: gemmaCollectionURL,
        expectedFiles: [
            ExpectedModelFile(path: "config.json", sizeBytes: 5955),
            ExpectedModelFile(path: "generation_config.json", sizeBytes: 181),
            ExpectedModelFile(path: "processor_config.json", sizeBytes: 902),
            ExpectedModelFile(path: "tokenizer.json", sizeBytes: 32_170_070),
            ExpectedModelFile(path: "tokenizer_config.json", sizeBytes: 1498),
            ExpectedModelFile(path: "model.safetensors.index.json", sizeBytes: 230_329),
            ExpectedModelFile(path: "model.safetensors", sizeBytes: 3_581_101_896, isLFS: true)
        ]
    )

    static let e4b = ModelCatalogItem(
        id: "gemma-4-e4b-4bit",
        provider: .gemma,
        displayName: "Gemma 4 E4B",
        repo: "mlx-community/gemma-4-e4b-4bit",
        quantization: "4-bit MLX",
        sizeBytes: 5_249_818_212,
        minDeviceNote: "需较新机型 · 4B 有效参数",
        repoURL: URL(string: "\(primaryHost)/mlx-community/gemma-4-e4b-4bit")!,
        collectionURL: gemmaCollectionURL,
        expectedFiles: [
            ExpectedModelFile(path: "config.json", sizeBytes: 6188),
            ExpectedModelFile(path: "generation_config.json", sizeBytes: 181),
            ExpectedModelFile(path: "processor_config.json", sizeBytes: 902),
            ExpectedModelFile(path: "tokenizer.json", sizeBytes: 32_170_070),
            ExpectedModelFile(path: "tokenizer_config.json", sizeBytes: 1498),
            ExpectedModelFile(path: "model.safetensors.index.json", sizeBytes: 251_749),
            ExpectedModelFile(path: "model.safetensors", sizeBytes: 5_217_361_182, isLFS: true)
        ]
    )

    // MARK: - 阿里千问 Qwen（移动端友好）
    static let qwenModels: [ModelCatalogItem] = [qwen06, qwen17, qwen4, qwen35, qwen35_2b]

    static let qwen06 = ModelCatalogItem(
        id: "Qwen3-0.6B-4bit",
        provider: .qwen,
        displayName: "Qwen3 0.6B",
        repo: "mlx-community/Qwen3-0.6B-4bit",
        quantization: "4-bit MLX",
        sizeBytes: 353_414_397,
        minDeviceNote: "超轻量 · 老机型/极低内存首选",
        repoURL: URL(string: "\(primaryHost)/mlx-community/Qwen3-0.6B-4bit")!,
        collectionURL: qwenCollectionURL,
        expectedFiles: [
            ExpectedModelFile(path: "added_tokens.json", sizeBytes: 707),
            ExpectedModelFile(path: "config.json", sizeBytes: 937),
            ExpectedModelFile(path: "merges.txt", sizeBytes: 1_671_853),
            ExpectedModelFile(path: "special_tokens_map.json", sizeBytes: 613),
            ExpectedModelFile(path: "tokenizer.json", sizeBytes: 11_422_654, isLFS: true),
            ExpectedModelFile(path: "tokenizer_config.json", sizeBytes: 9706),
            ExpectedModelFile(path: "vocab.json", sizeBytes: 2_776_833),
            ExpectedModelFile(path: "model.safetensors.index.json", sizeBytes: 49_731),
            ExpectedModelFile(path: "model.safetensors", sizeBytes: 335_450_584, isLFS: true)
        ]
    )

    static let qwen17 = ModelCatalogItem(
        id: "Qwen3-1.7B-4bit",
        provider: .qwen,
        displayName: "Qwen3 1.7B",
        repo: "mlx-community/Qwen3-1.7B-4bit",
        quantization: "4-bit MLX",
        sizeBytes: 986_644_023,
        minDeviceNote: "轻量 · 移动端推荐",
        repoURL: URL(string: "\(primaryHost)/mlx-community/Qwen3-1.7B-4bit")!,
        collectionURL: qwenCollectionURL,
        expectedFiles: [
            ExpectedModelFile(path: "added_tokens.json", sizeBytes: 707),
            ExpectedModelFile(path: "config.json", sizeBytes: 937),
            ExpectedModelFile(path: "merges.txt", sizeBytes: 1_671_853),
            ExpectedModelFile(path: "special_tokens_map.json", sizeBytes: 613),
            ExpectedModelFile(path: "tokenizer.json", sizeBytes: 11_422_654, isLFS: true),
            ExpectedModelFile(path: "tokenizer_config.json", sizeBytes: 9706),
            ExpectedModelFile(path: "vocab.json", sizeBytes: 2_776_833),
            ExpectedModelFile(path: "model.safetensors.index.json", sizeBytes: 49_731),
            ExpectedModelFile(path: "model.safetensors", sizeBytes: 968_080_210, isLFS: true)
        ]
    )

    static let qwen4 = ModelCatalogItem(
        id: "Qwen3-4B-4bit",
        provider: .qwen,
        displayName: "Qwen3 4B",
        repo: "mlx-community/Qwen3-4B-4bit",
        quantization: "4-bit MLX",
        sizeBytes: 2_281_551_120,
        minDeviceNote: "均衡 · 移动端主力",
        repoURL: URL(string: "\(primaryHost)/mlx-community/Qwen3-4B-4bit")!,
        collectionURL: qwenCollectionURL,
        expectedFiles: [
            ExpectedModelFile(path: "added_tokens.json", sizeBytes: 707),
            ExpectedModelFile(path: "config.json", sizeBytes: 937),
            ExpectedModelFile(path: "merges.txt", sizeBytes: 1_671_853),
            ExpectedModelFile(path: "special_tokens_map.json", sizeBytes: 613),
            ExpectedModelFile(path: "tokenizer.json", sizeBytes: 11_422_654, isLFS: true),
            ExpectedModelFile(path: "tokenizer_config.json", sizeBytes: 9706),
            ExpectedModelFile(path: "vocab.json", sizeBytes: 2_776_833),
            ExpectedModelFile(path: "model.safetensors.index.json", sizeBytes: 63_924),
            ExpectedModelFile(path: "model.safetensors", sizeBytes: 2_263_022_529, isLFS: true)
        ]
    )

    static let qwen35 = ModelCatalogItem(
        id: "Qwen3.5-4B-MLX-4bit",
        provider: .qwen,
        displayName: "Qwen3.5 4B Omni",
        repo: "mlx-community/Qwen3.5-4B-MLX-4bit",
        quantization: "4-bit MLX（多模态）",
        sizeBytes: 3_057_417_826,
        minDeviceNote: "最新一代 Qwen3.5 · 图文多模态",
        repoURL: URL(string: "\(primaryHost)/mlx-community/Qwen3.5-4B-MLX-4bit")!,
        collectionURL: qwenCollectionURL,
        isMultimodal: true,
        expectedFiles: [
            ExpectedModelFile(path: "chat_template.jinja", sizeBytes: 7756),
            ExpectedModelFile(path: "config.json", sizeBytes: 3366),
            ExpectedModelFile(path: "preprocessor_config.json", sizeBytes: 390),
            ExpectedModelFile(path: "processor_config.json", sizeBytes: 1300),
            ExpectedModelFile(path: "video_preprocessor_config.json", sizeBytes: 385),
            ExpectedModelFile(path: "tokenizer.json", sizeBytes: 19_989_343),
            ExpectedModelFile(path: "tokenizer_config.json", sizeBytes: 1139),
            ExpectedModelFile(path: "vocab.json", sizeBytes: 6_722_759),
            ExpectedModelFile(path: "model.safetensors.index.json", sizeBytes: 101_944),
            ExpectedModelFile(path: "model.safetensors", sizeBytes: 3_034_300_695, isLFS: true)
        ]
    )

    /// Qwen3.5 2B Omni（端侧多模态 · MLX 4bit）。
    ///
    /// 这是阿里 Qwen3.5 系列的 2B 多模态版本，由 mlx-community 用 mlx-vlm 从
    /// `Qwen/Qwen3.5-2B` 转换而来，包含视觉/视频预处理器配置（preprocessor_config.json /
    /// processor_config.json / video_preprocessor_config.json）与原生 chat_template.jinja，
    /// 支持 `enable_thinking` 开关与 `</think>` 思考标签格式。
    ///
    /// 体积约 1.75GB，是 Qwen3.5 多模态里移动端最轻量的选择。
    static let qwen35_2b = ModelCatalogItem(
        id: "Qwen3.5-2B-MLX-4bit",
        provider: .qwen,
        displayName: "Qwen3.5 2B Omni",
        repo: "mlx-community/Qwen3.5-2B-MLX-4bit",
        quantization: "4-bit MLX（多模态）",
        sizeBytes: 1_749_078_691,
        minDeviceNote: "最新一代 Qwen3.5 · 2B 多模态 · 移动端轻量首选",
        repoURL: URL(string: "\(primaryHost)/mlx-community/Qwen3.5-2B-MLX-4bit")!,
        collectionURL: qwenCollectionURL,
        isMultimodal: true,
        expectedFiles: [
            ExpectedModelFile(path: "chat_template.jinja", sizeBytes: 7755),
            ExpectedModelFile(path: "config.json", sizeBytes: 3113),
            ExpectedModelFile(path: "preprocessor_config.json", sizeBytes: 390),
            ExpectedModelFile(path: "processor_config.json", sizeBytes: 1300),
            ExpectedModelFile(path: "video_preprocessor_config.json", sizeBytes: 385),
            ExpectedModelFile(path: "tokenizer.json", sizeBytes: 19_989_343, isLFS: true),
            ExpectedModelFile(path: "tokenizer_config.json", sizeBytes: 1139),
            ExpectedModelFile(path: "vocab.json", sizeBytes: 6_722_759),
            ExpectedModelFile(path: "model.safetensors.index.json", sizeBytes: 81_722),
            ExpectedModelFile(path: "model.safetensors", sizeBytes: 1_722_271_785, isLFS: true)
        ]
    )

    /// 合并目录（全部可下载项）。
    static let all: [ModelCatalogItem] = gemmaModels + qwenModels

    /// 按提供方分组，供设置页分组展示。
    static let providers: [(provider: ModelProvider, models: [ModelCatalogItem])] = [
        (.gemma, gemmaModels),
        (.qwen, qwenModels)
    ]

    /// 由 HF repo 推导 <modelId> 沙盒目录名（last path component）。
    static func modelID(for repo: String) -> String {
        repo.components(separatedBy: "/").last ?? repo
    }

    /// 把 catalog 项的静态预期清单转换成下载管理器使用的 [ModelFileEntry]。
    /// 网络 fetchFileList 失败 / 解析失败时，下载器使用此结果兜底，保证文件完整。
    static func expectedFileEntries(for item: ModelCatalogItem) -> [ModelFileEntry] {
        item.expectedFiles.map { ModelFileEntry.from(expected: $0, repo: item.repo) }
    }
}

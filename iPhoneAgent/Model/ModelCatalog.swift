// iPhoneAgent · Model Layer
// 静态模型目录（离线优先，首次可联网校验）。

import Foundation

/// 内置本地模型目录（Gemma 4 + 千问 Qwen）。数据离线可用，无需联网即可展示。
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
        sizeBytes: 2_500_000_000,
        minDeviceNote: "手机最适配 · 2B 有效参数",
        repoURL: URL(string: "\(primaryHost)/mlx-community/gemma-4-e2b-4bit")!,
        collectionURL: gemmaCollectionURL
    )

    static let e4b = ModelCatalogItem(
        id: "gemma-4-e4b-4bit",
        provider: .gemma,
        displayName: "Gemma 4 E4B",
        repo: "mlx-community/gemma-4-e4b-4bit",
        quantization: "4-bit MLX",
        sizeBytes: 3_600_000_000,
        minDeviceNote: "需较新机型 · 4B 有效参数",
        repoURL: URL(string: "\(primaryHost)/mlx-community/gemma-4-e4b-4bit")!,
        collectionURL: gemmaCollectionURL
    )

    // MARK: - 阿里千问 Qwen（移动端友好）
    static let qwenModels: [ModelCatalogItem] = [qwen06, qwen17, qwen4, qwen35]

    static let qwen06 = ModelCatalogItem(
        id: "Qwen3-0.6B-4bit",
        provider: .qwen,
        displayName: "Qwen3 0.6B",
        repo: "mlx-community/Qwen3-0.6B-4bit",
        quantization: "4-bit MLX",
        sizeBytes: 335_000_000,
        minDeviceNote: "超轻量 · 老机型/极低内存首选",
        repoURL: URL(string: "\(primaryHost)/mlx-community/Qwen3-0.6B-4bit")!,
        collectionURL: qwenCollectionURL
    )

    static let qwen17 = ModelCatalogItem(
        id: "Qwen3-1.7B-4bit",
        provider: .qwen,
        displayName: "Qwen3 1.7B",
        repo: "mlx-community/Qwen3-1.7B-4bit",
        quantization: "4-bit MLX",
        sizeBytes: 968_000_000,
        minDeviceNote: "轻量 · 移动端推荐",
        repoURL: URL(string: "\(primaryHost)/mlx-community/Qwen3-1.7B-4bit")!,
        collectionURL: qwenCollectionURL
    )

    static let qwen4 = ModelCatalogItem(
        id: "Qwen3-4B-4bit",
        provider: .qwen,
        displayName: "Qwen3 4B",
        repo: "mlx-community/Qwen3-4B-4bit",
        quantization: "4-bit MLX",
        sizeBytes: 2_400_000_000,
        minDeviceNote: "均衡 · 移动端主力",
        repoURL: URL(string: "\(primaryHost)/mlx-community/Qwen3-4B-4bit")!,
        collectionURL: qwenCollectionURL
    )

    static let qwen35 = ModelCatalogItem(
        id: "Qwen3.5-4B-MLX-4bit",
        provider: .qwen,
        displayName: "Qwen3.5 4B",
        repo: "mlx-community/Qwen3.5-4B-MLX-4bit",
        quantization: "4-bit MLX（多模态）",
        sizeBytes: 3_060_000_000,
        minDeviceNote: "最新一代 Qwen3.5 · 图文多模态",
        repoURL: URL(string: "\(primaryHost)/mlx-community/Qwen3.5-4B-MLX-4bit")!,
        collectionURL: qwenCollectionURL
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
}

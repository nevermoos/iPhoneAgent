// iPhoneAgent · Model Layer
// 静态模型目录（离线优先，首次可联网校验）。

import Foundation

/// 内置 Gemma 4 本地模型目录。数据离线可用，无需联网即可展示。
enum ModelCatalog {
    /// 国内可访问的 HuggingFace 镜像（默认下载源）；
    /// huggingface.co 作为海外兜底，仅当镜像不可用时回退。
    static let primaryHost = "https://hf-mirror.com"
    static let fallbackHost = "https://huggingface.co"

    static let collectionURL = URL(string: "\(primaryHost)/collections/google/gemma-4")!
    static let all: [ModelCatalogItem] = [e2b, e4b]

    static let e2b = ModelCatalogItem(
        id: "gemma-4-e2b-4bit",
        displayName: "Gemma 4 E2B",
        repo: "mlx-community/gemma-4-e2b-4bit",
        quantization: "4-bit MLX",
        sizeBytes: 2_500_000_000,
        minDeviceNote: "手机最适配 · 2B 有效参数",
        repoURL: URL(string: "\(primaryHost)/mlx-community/gemma-4-e2b-4bit")!,
        collectionURL: collectionURL
    )

    static let e4b = ModelCatalogItem(
        id: "gemma-4-e4b-4bit",
        displayName: "Gemma 4 E4B",
        repo: "mlx-community/gemma-4-e4b-4bit",
        quantization: "4-bit MLX",
        sizeBytes: 3_600_000_000,
        minDeviceNote: "需较新机型 · 4B 有效参数",
        repoURL: URL(string: "\(primaryHost)/mlx-community/gemma-4-e4b-4bit")!,
        collectionURL: collectionURL
    )

    /// 由 HF repo 推导 <modelId> 沙盒目录名（last path component）。
    static func modelID(for repo: String) -> String {
        repo.components(separatedBy: "/").last ?? repo
    }
}

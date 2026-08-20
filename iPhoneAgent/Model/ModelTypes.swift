// iPhoneAgent · Model Layer
// 设置页本地模型（Gemma 4）下载管理的共享数据模型。

import Foundation

/// 模型提供方，用于在设置页按厂商分组展示。
enum ModelProvider: String, CaseIterable, Sendable, Identifiable, Hashable, Codable {
    case gemma = "gemma"
    case qwen = "qwen"
    var id: String { rawValue }
    var displayName: String {
        switch self {
        case .gemma: return "Google Gemma"
        case .qwen: return "阿里千问 Qwen"
        }
    }
}

/// 单个可下载模型目录项（静态目录 / 离线优先）。
struct ModelCatalogItem: Identifiable, Sendable, Codable, Hashable {
    let id: String            // 同 <modelId> = HF repo 末段，如 "gemma-4-e4b-4bit"
    let provider: ModelProvider // 所属厂商（Gemma / Qwen）
    let displayName: String   // "Gemma 4 E2B"
    let repo: String          // "mlx-community/gemma-4-e2b-4bit"
    let quantization: String  // "4-bit MLX"
    let sizeBytes: Int64      // 估算总体积，用于进度总览（≈2.5GB / 3.6GB）
    let minDeviceNote: String // "手机最适配 · 2B 有效参数"
    let repoURL: URL          // HF 仓库页
    let collectionURL: URL    // 官方合集
    /// 是否多模态（支持图片输入）。VLM 模型在 expectedFiles 里会带 preprocessor_config.json /
    /// video_preprocessor_config.json / chat_template.jinja。UI 据此决定是否显示「+」选图按钮。
    let isMultimodal: Bool
    /// 离线优先的预期文件清单（路径 + LFS 字节大小）。
    /// 当 hf-mirror / huggingface tree API 暂不可达时，下载器退回到此清单，避免
    /// 「只下一个 model.safetensors 就显示完成，启用后 MLX 找不到 config.json」的场景。
    let expectedFiles: [ExpectedModelFile]

    /// 不内嵌静态清单的便捷初始化（被未来扩展示例/单元测试用）。
    init(id: String, provider: ModelProvider, displayName: String, repo: String,
         quantization: String, sizeBytes: Int64, minDeviceNote: String,
         repoURL: URL, collectionURL: URL) {
        self.init(id: id, provider: provider, displayName: displayName, repo: repo,
                  quantization: quantization, sizeBytes: sizeBytes,
                  minDeviceNote: minDeviceNote, repoURL: repoURL,
                  collectionURL: collectionURL, isMultimodal: false, expectedFiles: [])
    }

    init(id: String, provider: ModelProvider, displayName: String, repo: String,
         quantization: String, sizeBytes: Int64, minDeviceNote: String,
         repoURL: URL, collectionURL: URL, isMultimodal: Bool = false,
         expectedFiles: [ExpectedModelFile]) {
        self.id = id
        self.provider = provider
        self.displayName = displayName
        self.repo = repo
        self.quantization = quantization
        self.sizeBytes = sizeBytes
        self.minDeviceNote = minDeviceNote
        self.repoURL = repoURL
        self.collectionURL = collectionURL
        self.isMultimodal = isMultimodal
        self.expectedFiles = expectedFiles
    }
}

/// 单个 MLX 仓库中期望下载的文件（离线兜底清单）。
/// 只保留 MLX 加载必须的小体积关键文件 + 权重 `.safetensors`。
/// 大型权重如 README.md / merges.txt / vocab.json 等都列出来以便用户得到「真实下载进度」。
struct ExpectedModelFile: Sendable, Codable, Hashable {
    /// 相对仓库根的路径，例如 "config.json" 或 "tokenizer.json"。
    let path: String
    /// 期望字节数（来自真实仓库 tree API / 大小写，含 LFS 真实大小）。
    /// LFS 文件的 `sizeBytes` 来自 `lfs.size`，非 LFS 直接是 `size`。
    let sizeBytes: Int64
    /// 是否 LFS（仅作为诊断/展示用途，下载走统一的 resolve/main 路径）。
    let isLFS: Bool

    init(path: String, sizeBytes: Int64, isLFS: Bool = false) {
        self.path = path
        self.sizeBytes = sizeBytes
        self.isLFS = isLFS
    }
}

/// HF 仓库内单个文件（来自 tree API 或静态兜底）。
struct ModelFileEntry: Identifiable, Sendable, Codable, Hashable {
    let id: String            // repo + "/" + path
    let path: String          // 相对仓库根路径
    let size: Int64?          // 字节；unknown 时为 nil
    let isLFS: Bool

    init(id: String, path: String, size: Int64?, isLFS: Bool) {
        self.id = id
        self.path = path
        self.size = size
        self.isLFS = isLFS
    }

    /// 从 [ExpectedModelFile] 构造，便于把静态清单透传给下载管理器。
    static func from(expected: ExpectedModelFile, repo: String) -> ModelFileEntry {
        ModelFileEntry(
            id: "\(repo)/\(expected.path)",
            path: expected.path,
            size: expected.sizeBytes,
            isLFS: expected.isLFS
        )
    }
}

/// 下载状态机。
enum DownloadState: Sendable, Equatable {
    case idle
    case fetchingList
    case downloading
    case paused
    case completed
    case failed(String)
    case cancelled
}

/// 聚合进度（跨文件）。
struct DownloadProgress: Sendable, Equatable {
    let itemID: String
    var receivedBytes: Int64
    var totalBytes: Int64     // 已确知用真实总和，否则回退 catalog.sizeBytes
    var fileIndex: Int
    var fileCount: Int
    var state: DownloadState
    var speedBytesPerSec: Double
    var errorMessage: String?
    var fraction: Double { totalBytes > 0 ? min(1, Double(receivedBytes) / Double(totalBytes)) : 0 }
}

/// 已下载模型元数据（持久化）。
struct DownloadedModel: Identifiable, Sendable, Codable, Hashable {
    let id: String            // = catalog item id
    let catalogItemID: String
    let directoryName: String // 沙盒目录名（<modelId>）
    let sizeBytes: Int64      // 实际磁盘占用
    let downloadedAt: Date
    var isEnabled: Bool
    var loadError: String?
}

/// 下载任务句柄（取消 / 恢复），由管理器在 @MainActor 实现。
@MainActor protocol DownloadHandle {
    func cancel()
    func resume()
}

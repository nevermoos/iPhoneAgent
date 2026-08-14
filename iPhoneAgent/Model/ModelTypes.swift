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
}

/// HF 仓库内单个文件（来自 tree API 或静态兜底）。
struct ModelFileEntry: Identifiable, Sendable, Codable, Hashable {
    let id: String            // repo + "/" + path
    let path: String          // 相对仓库根路径
    let size: Int64?          // 字节；unknown 时为 nil
    let isLFS: Bool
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

import Foundation

/// AI 提供方类型。
///
/// 全部走端侧本地模型，不再支持云端 API：
/// - `onDevice`：设备端 Apple Foundation Models，完全离线、隐私优先（一次性文本分析）。
/// - `qwenLocal`：下载到本地的 MLX 量化模型（千问3.5），经 `mlx-swift-lm`
///   引擎在 Apple Silicon 上离线运行，流式对话与多模态分析。
enum AIProviderKind: String, Codable, CaseIterable, Identifiable {
    case onDevice = "onDevice"
    case qwenLocal = "qwenLocal"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .onDevice: return "设备端模型（离线）"
        case .qwenLocal: return "本地模型（离线）"
        }
    }

    /// 是否完全在设备端离线运行（不上传数据）。全部为本地，恒为 true。
    var isLocal: Bool { true }

    /// 是否支持图片（多模态）分析。
    var supportsImage: Bool {
        switch self {
        case .qwenLocal: return true
        case .onDevice: return false
        }
    }
}

/// 持久化的 AI 相关设置（仅本地端侧模型相关字段）。
///
/// 全部走端侧本地模型，不再保存云端 API Key（原 Keychain 持久化已移除）与
/// 云端模型选择（textModel / visionModel）与提供方切换（activeProviderKind）。
struct AppAISettings: Codable {
    /// 已下载到本地的模型元信息。
    var downloaded: [DownloadedModelMeta] = []
    /// 当前选中的本地 MLX 模型条目 id（用于 `.qwenLocal` 提供方与流式对话引擎解析）。
    var selectedLocalModelID: String? = nil
}

/// 已下载模型的元信息（实际文件存放在 App Document/Models 目录）。
struct DownloadedModelMeta: Codable, Identifiable {
    let id: String
    let sizeBytes: Int64
}

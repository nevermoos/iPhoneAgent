// iPhoneAgent
// 统一错误类型，跨所有层抛出，UI 捕获后转友好提示。

import Foundation

enum AgentError: LocalizedError, Sendable {
    case permissionDenied(String)
    case healthDataUnavailable
    case photoLibraryUnavailable
    case modelNotReady
    case modelLoadFailed(String)
    case engineUnavailable(String)
    case toolExecutionFailed(String)
    case intentParseFailed
    case persistenceFailed(String)
    case invalidArgument(String)

    var errorDescription: String? {
        switch self {
        case .permissionDenied(let m): return "权限被拒绝：\(m)"
        case .healthDataUnavailable: return "健康数据不可用（设备不支持或未授权）"
        case .photoLibraryUnavailable: return "照片库不可用（未授权或读取失败）"
        case .modelNotReady: return "模型尚未就绪"
        case .modelLoadFailed(let m): return "模型加载失败：\(m)"
        case .engineUnavailable(let m): return "引擎不可用：\(m)"
        case .toolExecutionFailed(let m): return "工具执行失败：\(m)"
        case .intentParseFailed: return "意图解析失败"
        case .persistenceFailed(let m): return "持久化失败：\(m)"
        case .invalidArgument(let m): return "参数无效：\(m)"
        }
    }
}

import Foundation

/// 全局统一错误类型。
///
/// ViewModel 中 `do/try/catch` 捕获后转换为 `RelateoError`，
/// 经 `@Published var error` 在 View 中以 `alert` 展示。
enum RelateoError: LocalizedError {
    /// 权限被拒绝。
    case permissionDenied(kind: RelateoPermissionKind)
    /// 相册仅受限访问（Limited）。
    case photoAccessLimited
    /// 人脸检测失败。
    case faceDetectionFailed
    /// 文字识别失败。
    case ocrFailed
    /// 通讯录访问失败。
    case contactsAccessFailed
    /// 持久化失败（包裹底层错误）。
    case persistenceFailed(Error)
    /// AI 能力暂不可用（MVP 为占位实现）。
    case aiNotAvailable
    /// 输入不合法（携带提示文案）。
    case invalidInput(String)
    /// 未知错误（包裹底层错误）。
    case unknown(Error)

    var errorDescription: String? {
        switch self {
        case .permissionDenied(let kind):
            let name = kind == .photos ? "相册" : "通讯录"
            return "\(name)权限被拒绝，请在系统设置中开启后再试。"
        case .photoAccessLimited:
            return "相册访问受限，仅能处理你手动选择的照片。"
        case .faceDetectionFailed:
            return "未能在图片中检测到人脸，请换一张更清晰的正脸照片。"
        case .ocrFailed:
            return "文字识别失败，请更换更清晰的微信截图。"
        case .contactsAccessFailed:
            return "读取通讯录失败，请稍后重试。"
        case .persistenceFailed(let error):
            return "数据保存失败：\(error.localizedDescription)"
        case .aiNotAvailable:
            return "AI 分析暂时不可用，请稍后重试。"
        case .invalidInput(let message):
            return message
        case .unknown(let error):
            return "发生未知错误：\(error.localizedDescription)"
        }
    }
}

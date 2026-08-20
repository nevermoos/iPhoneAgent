import Foundation

/// 人脉来源类型。
///
/// 采用 `Int` 原始值以便 SwiftData 持久化，并遵循 `Codable`。
enum SourceType: Int, Codable {
    /// 相册人脸聚类导入。
    case photo = 0
    /// 微信好友主页截图 OCR 导入。
    case wechatScreenshot = 1
    /// 通讯录导入。
    case contacts = 2
    /// 手动建卡。
    case manual = 3
    /// AI 智能解析导入。
    case aiImport = 4

    /// 用于 UI 展示的中文名称。
    var displayName: String {
        switch self {
        case .photo: return "相册"
        case .wechatScreenshot: return "微信截图"
        case .contacts: return "通讯录"
        case .manual: return "手动"
        case .aiImport: return "AI 解析"
        }
    }
}

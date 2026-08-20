import UIKit

/// 轻量触感反馈（无状态，Swift 6 安全）。
///
/// P2 微交互：在删除 / 下拉刷新 / 转场等关键交互处触发，提升操作确认感。
enum Haptics {
    /// 轻微冲击反馈（默认 light）。
    static func impact(_ style: UIImpactFeedbackGenerator.FeedbackStyle = .light) {
        UIImpactFeedbackGenerator(style: style).impactOccurred()
    }

    /// 选择变化反馈（如切换列表 / 网格）。
    static func selection() {
        UISelectionFeedbackGenerator().selectionChanged()
    }

    /// 通知反馈：成功 / 警告 / 错误。
    static func notify(_ type: UINotificationFeedbackGenerator.FeedbackType) {
        UINotificationFeedbackGenerator().notificationOccurred(type)
    }
}

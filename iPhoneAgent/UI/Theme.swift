// iPhoneAgent · UI Layer
// 颜色 / 字体 / 间距等视觉常量，统一现代简洁风格。

import SwiftUI

enum Theme {
    static let accent = Color.accentColor
    static let bubbleUser = Color(.systemBlue)
    static let bubbleAssistant = Color(.secondarySystemBackground)
    static let background = Color(.systemBackground)
    static let textOnUserBubble = Color.white
    static let textPrimary = Color(.label)
    static let textSecondary = Color(.secondaryLabel)

    static let fontBody = Font.system(.body)
    static let fontCaption = Font.system(.caption)

    static let spacing: CGFloat = 12
    static let radius: CGFloat = 16
    static let maxBubbleWidthRatio: CGFloat = 0.78
}

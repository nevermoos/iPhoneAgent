// iPhoneAgent · UI Layer
// 设计系统：自定义主题色 + 设计令牌。
// 参考 Noema 的 ChatTheme/Color+App 思路（用 opacity 派生发丝线与安静面），
// 并采用更鲜明的「靛蓝 → 紫」主题色，营造端侧 AI 的静谧高级感。

import SwiftUI

enum Theme {
    // MARK: - 主题色（优化后的主色）
    /// 主强调色：靛蓝
    static let accent = Color(hex: 0x6366F1)
    /// 辅助强调色：紫
    static let accent2 = Color(hex: 0x8B5CF6)
    /// 主题渐变（用于图标、英雄态）
    static let accentGradient = LinearGradient(
        colors: [Color(hex: 0x6366F1), Color(hex: 0x8B5CF6)],
        startPoint: .topLeading, endPoint: .bottomTrailing
    )
    /// 强调色的柔和底色（用于图标背景等）
    static let accentSoft = Color(hex: 0x6366F1).opacity(0.14)

    // MARK: - 表面（opacity 派生，自动适配明暗）
    static let background = Color(.systemBackground)
    static let backgroundGrouped = Color(.systemGroupedBackground)
    static let surface = Color(.secondarySystemBackground)
    /// 发丝线
    static let hairline = Color.primary.opacity(0.10)
    /// 安静表面（次级按钮、内嵌区域）
    static let quietSurface = Color.primary.opacity(0.06)

    // MARK: - 气泡
    static let bubbleUser = Color(hex: 0x6366F1)
    static let bubbleAssistant = Color(.secondarySystemBackground)
    static let textOnUserBubble = Color.white
    static let textPrimary = Color(.label)
    static let textSecondary = Color(.secondaryLabel)
    static let textTertiary = Color(.tertiaryLabel)

    // MARK: - 字体
    static let fontBody = Font.system(.body)
    static let fontCaption = Font.system(.caption)
    static let fontTitle = Font.system(.title, design: .rounded).weight(.semibold)
    static let fontHeadline = Font.system(.headline, design: .rounded)

    // MARK: - 度量
    static let spacing: CGFloat = 12
    static let radius: CGFloat = 18
    static let radiusLarge: CGFloat = 26
    static let maxBubbleWidthRatio: CGFloat = 0.78
}

extension Color {
    /// 由 0xRRGGBB 构造颜色。
    init(hex: UInt32, opacity: Double = 1.0) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: opacity)
    }
}

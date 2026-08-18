// iPhoneAgent · UI Layer
// 设计系统：靛紫（Indigo）主题 + 设计令牌。
// 参考 Noema 的 ChatTheme / Color+App 思路：表面用 Color.primary.opacity 派生，
// 自动适配明暗；圆角/间距/动效集中为令牌，全工程统一引用。
//
// 主题气质：Apple Intelligence 风的「靛蓝 → 紫」渐变，营造端侧 AI 的
// 静谧、可信与高级感。强调色克制，主要靠材质与排版出质感。

import SwiftUI

// MARK: - 设计令牌

enum Theme {
    // MARK: 主题色（靛紫 Indigo）
    /// 主强调色：靛蓝（Indigo 500）。用于图标、按钮、链接、用户气泡。
    static let accent = Color(hex: 0x6366F1)
    /// 辅助强调色：紫（Violet 500）。用于渐变终点、次级强调。
    static let accent2 = Color(hex: 0x8B5CF6)
    /// 第三强调：粉紫，用于英雄态多色渐变的一抹亮色（Apple Intelligence 感）。
    static let accent3 = Color(hex: 0xD946EF)

    /// 标志性渐变（靛蓝 → 紫），用于图标、英雄态、进度条等。
    static let accentGradient = LinearGradient(
        colors: [Color(hex: 0x6366F1), Color(hex: 0x8B5CF6)],
        startPoint: .topLeading, endPoint: .bottomTrailing
    )
    /// 英雄态多色渐变（靛蓝 → 紫 → 粉紫），更具 Apple Intelligence 气质。
    static let heroGradient = LinearGradient(
        colors: [Color(hex: 0x6366F1), Color(hex: 0x8B5CF6), Color(hex: 0xD946EF)],
        startPoint: .topLeading, endPoint: .bottomTrailing
    )
    /// 强调色的柔和底色（图标背景、chip 选中态等）。
    static let accentSoft = Color(hex: 0x6366F1).opacity(0.14)
    /// 强调色的更淡底色（大面积安静强调）。
    static let accentFaint = Color(hex: 0x6366F1).opacity(0.08)

    // MARK: 表面（opacity 派生，自动适配明暗）
    static let background = Color(.systemBackground)
    static let backgroundGrouped = Color(.systemGroupedBackground)
    static let surface = Color(.secondarySystemBackground)
    static let surfaceElevated = Color(.tertiarySystemBackground)
    /// 发丝线：分隔/描边
    static let hairline = Color.primary.opacity(0.10)
    /// 安静表面：次级按钮、内嵌区域
    static let quietSurface = Color.primary.opacity(0.06)
    /// 卡片表面
    static let cardSurface = Color(.secondarySystemGroupedBackground)

    // MARK: 语义色
    static let success = Color.green
    static let warning = Color.orange
    static let danger = Color.red

    // MARK: 气泡
    static let bubbleUser = Color(hex: 0x6366F1)
    static let bubbleAssistant = Color(.secondarySystemBackground)
    static let textOnUserBubble = Color.white
    static let textPrimary = Color(.label)
    static let textSecondary = Color(.secondaryLabel)
    static let textTertiary = Color(.tertiaryLabel)

    // MARK: 字体
    static let fontBody = Font.system(.body)
    static let fontCaption = Font.system(.caption)
    static let fontCaption2 = Font.system(.caption2)
    static let fontFootnote = Font.system(.footnote)
    static let fontTitle = Font.system(.title, design: .rounded).weight(.semibold)
    static let fontTitle2 = Font.system(.title2, design: .rounded).weight(.semibold)
    static let fontHeadline = Font.system(.headline, design: .rounded)
    static let fontSubheadline = Font.system(.subheadline, design: .rounded)

    // MARK: 间距令牌（Noema ChatTheme 风格）
    static let spacingXS: CGFloat = 4
    static let spacingS: CGFloat = 8
    static let spacing: CGFloat = 12
    static let spacingL: CGFloat = 16
    static let spacingXL: CGFloat = 24
    static let spacingXXL: CGFloat = 32

    // MARK: 圆角令牌
    /// 小控件（tag、按钮内嵌）
    static let radiusControl: CGFloat = 10
    /// 卡片/行表面
    static let radiusSurface: CGFloat = 14
    /// 气泡
    static let radius: CGFloat = 18
    /// Composer / 大卡片
    static let radiusLarge: CGFloat = 24
    /// 全圆角（药丸）
    static let radiusPill: CGFloat = .infinity

    // MARK: 布局
    static let maxBubbleWidthRatio: CGFloat = 0.78
    static let conversationMaxWidth: CGFloat = 760
    static let composerMaxWidth: CGFloat = 760
}

// MARK: - 动效令牌（reduce-motion 感知）

enum AppMotion {
    /// 标准弹簧：响应 0.45，阻尼 0.85（自然、不轻浮）。
    static func spring(reduceMotion: Bool = false) -> Animation {
        reduceMotion ? .easeInOut(duration: 0.2) : .spring(response: 0.45, dampingFraction: 0.85)
    }
    /// 轻快弹簧：用于芯片选中、小提示。
    static func snappy(reduceMotion: Bool = false) -> Animation {
        reduceMotion ? .easeInOut(duration: 0.15) : .spring(response: 0.3, dampingFraction: 0.8)
    }
    /// 流式过渡：用于消息追加/滚动。
    static func streaming(reduceMotion: Bool = false) -> Animation {
        reduceMotion ? .easeInOut(duration: 0.001) : .easeOut(duration: 0.25)
    }
}

// MARK: - Color 扩展

extension Color {
    /// 由 0xRRGGBB 构造颜色。
    init(hex: UInt32, opacity: Double = 1.0) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: opacity)
    }
}

// MARK: - View 扩展（常用修饰便捷入口）

extension View {
    /// 应用标准卡片表面：圆角 + 卡片底色 + 发丝线描边。
    func cardSurface(cornerRadius: CGFloat = Theme.radiusSurface) -> some View {
        background(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(Theme.cardSurface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .stroke(Theme.hairline, lineWidth: 0.8)
        )
    }
}

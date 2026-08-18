// iPhoneAgent · UI Layer
// 设计系统：完整还原 ardot 视觉交互稿「iphoneagent」（浅色规范）。
// 所有颜色 / 圆角 / 间距 / 阴影均取自设计稿，确保 UI 与设计稿视觉一致。

import SwiftUI

enum Theme {
    // MARK: - 调色板（取自设计稿 hex）
    static let background      = Color(hex: 0xF2F2F7)   // 页面底色
    static let surface         = Color.white            // 卡片表面
    static let cardSurface     = Color.white
    static let hairline        = Color.black.opacity(0.08)
    static let divider         = Color(hex: 0xE5E5EA)

    static let textPrimary     = Color(hex: 0x1C1C1E)
    static let textSecondary   = Color(hex: 0x6B6E70)
    static let textTertiary    = Color(hex: 0x8E8E93)

    static let accent          = Color(hex: 0x6366F1)   // 主强调色（indigo-500）
    static let accent2         = Color(hex: 0x8B5CF6)
    static let accentTint      = Color(hex: 0x6366F1).opacity(0.12)
    static let accentSoft      = Color(hex: 0x6366F1).opacity(0.12)
    static let accentGradient  = LinearGradient(
        colors: [Color(hex: 0x6366F1), Color(hex: 0x8B5CF6)],
        startPoint: .leading, endPoint: .trailing
    )

    static let photoBlue       = Color(hex: 0x3B82F6)
    static let statusGreen     = Color(hex: 0x34C759)
    static let success         = Color(hex: 0x34C759)
    static let successTint     = Color(hex: 0x34C759).opacity(0.12)
    static let warning         = Color(hex: 0xF59E0B)
    static let danger          = Color(hex: 0xFF3B30)
    static let dangerTint      = Color(hex: 0xFF3B30).opacity(0.12)

    static let bubbleUser      = Color.clear
    static let bubbleAssistant = Color(hex: 0xF2F2F7)
    static let textOnUserBubble = Color.white
    static let quietSurface    = Color(hex: 0xF2F2F7)

    // MARK: - 圆角
    static let radius: CGFloat         = 16
    static let radiusRow: CGFloat      = 12
    static let radiusCard: CGFloat     = 16
    static let radiusBubble: CGFloat   = 18
    static let radiusControl: CGFloat  = 12
    static let radiusLarge: CGFloat    = 24
    static let radiusPill: CGFloat     = 24
    static let radiusTile: CGFloat     = 12
    static let radiusTileLarge: CGFloat = 14

    // MARK: - 间距
    static let spacing: CGFloat = 16

    // MARK: - 布局
    static let maxBubbleWidthRatio: CGFloat = 0.84

    // MARK: - 字体（设计稿基于 Inter，iOS 以系统字体近似）
    static let fontLargeTitle  = Font.system(size: 32, weight: .bold)
    static let fontTitle       = Font.system(size: 24, weight: .bold)
    static let fontHeadline    = Font.system(size: 17, weight: .semibold)
    static let fontBody        = Font.system(size: 15, weight: .regular)
    static let fontSubheadline = Font.system(size: 15, weight: .regular)
    static let fontCaption     = Font.system(size: 13, weight: .regular)
    static let fontCaption2    = Font.system(size: 12, weight: .regular)
    static let fontFootnote    = Font.system(size: 12, weight: .regular)
    static let fontSection     = Font.system(size: 13, weight: .medium)
}

// MARK: - 投影规范（设计稿的三档）
extension Theme {
    enum Elevation {
        case none, card, chip, composer

        var opacity: Double {
            switch self {
            case .none: return 0
            case .card: return 0.05
            case .chip: return 0.05
            case .composer: return 0.08
            }
        }
        var radius: CGFloat {
            switch self {
            case .none: return 0
            case .card: return 8
            case .chip: return 10
            case .composer: return 16
            }
        }
        var y: CGFloat {
            switch self {
            case .none: return 0
            case .card: return 2
            case .chip: return 3
            case .composer: return 4
            }
        }
    }
}

// MARK: - 通用外观修饰
extension View {
    /// 设计稿白色卡片：圆角 + 发丝边框 + 可选投影。
    func surfaceCard(radius: CGFloat = Theme.radius,
                     elevation: Theme.Elevation = .card) -> some View {
        self
            .background(Theme.surface,
                        in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .stroke(Theme.hairline, lineWidth: 0.8)
            )
            .shadow(color: .black.opacity(elevation.opacity),
                    radius: elevation.radius,
                    y: elevation.y)
    }

    /// 兼容旧调用的小尺寸表面（图标底衬等）。
    func cardSurface(cornerRadius: CGFloat = 10) -> some View {
        self
            .background(Theme.cardSurface,
                        in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(Theme.hairline, lineWidth: 0.8)
            )
    }
}

// MARK: - 设计稿复用组件

/// 圆角图标底衬：12% 透明度的强调色方块 + 同色图标（与健康/照片/位置/模型等切片一致）。
struct IconTile: View {
    let systemName: String
    var tint: Color = Theme.accent
    var size: CGFloat = 42
    var iconSize: CGFloat = 20
    var radius: CGFloat = Theme.radiusTile

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: iconSize, weight: .semibold))
            .foregroundStyle(tint)
            .frame(width: size, height: size)
            .background(tint.opacity(0.12),
                        in: RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}

/// 分组小标题（如「通用」「关于」「可选模型」）。
struct SectionHeader: View {
    let title: String
    var body: some View {
        Text(title)
            .font(Theme.fontSection)
            .foregroundStyle(Theme.textTertiary)
            .textCase(nil)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 4)
    }
}

/// 状态药丸（如「已启用」「已停用」），左侧可选圆点。
struct StatusPill: View {
    let text: String
    var foreground: Color = Theme.textSecondary
    var background: Color = Theme.quietSurface
    var dot: Color? = nil

    var body: some View {
        HStack(spacing: 5) {
            if let dot {
                Circle()
                    .fill(dot)
                    .frame(width: 6, height: 6)
            }
            Text(text)
                .font(Theme.fontCaption)
                .foregroundStyle(foreground)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(background, in: Capsule())
    }
}

extension Color {
    init(hex: UInt32) {
        let r = Double((hex >> 16) & 0xFF) / 255
        let g = Double((hex >> 8) & 0xFF) / 255
        let b = Double(hex & 0xFF) / 255
        self.init(.sRGB, red: r, green: g, blue: b, opacity: 1)
    }
}

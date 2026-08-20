import SwiftUI

// MARK: - 色彩令牌
//
// 注意：`appPrimary` / `appBackground` / `appTextPrimary` / `appTextSecondary` /
// `appSurface` / `appSeparator` / `appSuccess` / `appWarning` / `appDanger` /
// `appOnPrimary` 已由 Assets.xcassets 配合 `ASSETCATALOG_COMPILER_GENERATE_SWIFT_ASSET_SYMBOL_EXTENSIONS`
// 自动生成（同名小写 `Color` 扩展），此处不再重复定义以免歧义。
// 仅 `appScrim` 为代码常量（无对应资源），在此补充。

extension Color {
    /// 遮罩层：代码常量，统一半透明黑（浅 / 深通用）。
    static var appScrim: Color { Color.black.opacity(0.4) }

    /// 次级填充底色：输入框 / 未选中胶囊等弱化容器（浅灰，深色自适应）。
    static var fillSecondary: Color { Color(.systemGray6) }

    /// 三级填充底色：比 `fillSecondary` 更弱。
    static var fillTertiary: Color { Color(.systemGray5) }

    /// 主色渐变（左上 → 右下），用于现代页头 / 强调元素。
    static var appPrimaryGradient: LinearGradient {
        LinearGradient(
            colors: [Color.appPrimary, Color.appPrimary.opacity(0.78)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }
}

// MARK: - 间距栅格

/// 4 / 8 / 12 / 16 / 20 / 24 / 32 间距令牌。
enum Spacing {
    static let xxs: CGFloat = 4
    static let xs: CGFloat = 8
    static let sm: CGFloat = 12
    static let md: CGFloat = 16
    static let lg: CGFloat = 20
    static let xl: CGFloat = 24
    static let xxl: CGFloat = 32

    /// 内容水平内缩：compact = 16，regular = 20（响应式）。
    static func screenHorizontal(_ scheme: UserInterfaceSizeClass?) -> CGFloat {
        scheme == .regular ? lg : md
    }

    /// 现代边到边画布下的内容左右留白（统一 20pt）。
    static let gutter: CGFloat = 20

    /// iPad / large regular 宽度下内容封顶居中的最大宽度；compact 下铺满。
    static func contentMaxWidth(_ scheme: UserInterfaceSizeClass?) -> CGFloat {
        scheme == .regular ? 720 : .infinity
    }
}

// MARK: - 设备档位

/// 设备档位（用于网格列数微调 / Dynamic Type 边界保护）。
///
/// 由 `UIScreen.main.bounds.width` + size-class 粗判，避免每视图 `GeometryReader`。
enum DeviceTier {
    case compactPhone   // SE / mini  (<350pt 宽)
    case standardPhone  // 标准       (<400pt 宽)
    case plusPhone      // Pro Max/Plus (>=400pt 宽)
    case pad            // regular size class

    /// 按屏幕宽度与 size-class 粗判当前档位。
    static func current(width: CGFloat, scheme: UserInterfaceSizeClass?) -> DeviceTier {
        if scheme == .regular { return .pad }
        switch width {
        case ..<350: return .compactPhone
        case ..<400: return .standardPhone
        default:     return .plusPhone
        }
    }

    /// 仅按 size-class 粗判（不读取 `UIScreen`，避免 Swift 6 主线程隔离风险）。
    /// compact 设备统一按现代大屏手机处理，列数微调交由 `gridMinimum` 与 `LazyVGrid` 自适应。
    static func current(scheme: UserInterfaceSizeClass?) -> DeviceTier {
        scheme == .regular ? .pad : .plusPhone
    }

    /// 网格最小列宽（compact 偏窄、regular 偏宽）。
    var gridMinimum: CGFloat {
        switch self {
        case .compactPhone:  return 100
        case .standardPhone: return 110
        case .plusPhone:     return 120
        case .pad:           return 160
        }
    }
}

// MARK: - Dynamic Type 护栏

extension View {
    /// 大标题 Dynamic Type 边界：允许缩放但限制最小可见比例 + 最多两行，避免过长截断溢出。
    func largeTitleSafe() -> some View {
        self.minimumScaleFactor(0.7).lineLimit(2)
    }

    /// 正文 Dynamic Type 边界：保证可读最小缩放。
    func bodyTextSafe() -> some View {
        self.minimumScaleFactor(0.85)
    }

    /// 媒体上可读文字护栏：在图片 / 渐变上叠一层极薄材质底，保证对比度（提案 A 对比度护栏）。
    func readableTextOnMedia() -> some View {
        self.padding(.horizontal, Spacing.sm)
            .padding(.vertical, Spacing.xxs)
            .background(.thinMaterial, in: RoundedRectangle(cornerRadius: Radius.sm))
    }
}

// MARK: - 圆角

/// 圆角令牌（胶囊使用 `.clipShape(Capsule())`）。
enum Radius {
    static let sm: CGFloat = 8
    static let md: CGFloat = 12
    static let lg: CGFloat = 16
    static let xl: CGFloat = 20
}

// MARK: - 阴影 / Elevation 层级

/// 层级（克制，玻璃拟态为主；仅在浮层 / 卡片边缘用极轻阴影）。
enum Elevation {
    case flat
    case raised
    case floating
    case overlay

    /// 该层级对应的阴影参数（颜色统一为 `Color.black`）。
    var shadow: (radius: CGFloat, y: CGFloat, opacity: Double) {
        switch self {
        case .flat: return (0, 0, 0)
        case .raised: return (1, 1, 0.05)
        case .floating: return (6, 3, 0.10)
        case .overlay: return (12, 6, 0.16)
        }
    }
}

// MARK: - 排版层级（Dynamic Type）

/// 排版令牌：基于 `Font.TextStyle`，随系统字号缩放；禁止硬编码文本高度。
enum AppTextStyle {
    case display
    case title
    case title2
    case title3
    case headline
    case body
    case callout
    case subheadline
    case footnote
    case caption
    case caption2

    /// 映射的 `Font.TextStyle`。
    var font: Font {
        switch self {
        case .display: return .largeTitle
        case .title: return .title
        case .title2: return .title2
        case .title3: return .title3
        case .headline: return .headline
        case .body: return .body
        case .callout: return .callout
        case .subheadline: return .subheadline
        case .footnote: return .footnote
        case .caption: return .caption
        case .caption2: return .caption2
        }
    }

    /// 字重。
    var weight: Font.Weight {
        switch self {
        case .display, .title2: return .bold
        case .title, .title3, .headline: return .semibold
        default: return .regular
        }
    }

    /// 默认文字色。
    var color: Color {
        switch self {
        case .subheadline, .footnote, .caption, .caption2:
            return .appTextSecondary
        default:
            return .appTextPrimary
        }
    }
}

extension View {
    /// 应用排版令牌：字体 + 字重 + 默认色（可用于 Text / Button / Label 等任意视图）。
    func appStyle(_ style: AppTextStyle) -> some View {
        self.font(style.font)
            .fontWeight(style.weight)
            .foregroundStyle(style.color)
    }
}

// MARK: - 字体快捷令牌

extension Font {
    /// 大标题（粗体）。
    static var appTitle: Font { .title.bold() }
    /// 卡片 / 分区标题。
    static var appHeadline: Font { .headline }
    /// 正文。
    static var appBody: Font { .body }
    /// 次级说明文字。
    static var appSubhead: Font { .subheadline }
    /// 脚注。
    static var appFootnote: Font { .footnote }
    /// 弱化说明 / 标签。
    static var appCaption: Font { .caption }
}

// MARK: - 主题解析

/// 按 `ColorScheme` 解析出的调色板（令牌色由 Asset Catalog 的 appearance 分支自动适配，
/// 此处仅做语义聚合，便于视图统一读取）。
struct AppTheme {
    let background: Color
    let surface: Color
    let separator: Color
    let primary: Color
    let isDark: Bool

    init(scheme: ColorScheme) {
        self.isDark = scheme == .dark
        self.background = .appBackground
        self.surface = .appSurface
        self.separator = .appSeparator
        self.primary = .appPrimary
    }
}

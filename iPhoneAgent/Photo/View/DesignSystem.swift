import SwiftUI
import Photos

// MARK: - 设计令牌（取自 ardot 视觉交互稿 PhotoManager）
//
// 设计语言：暗色主题 + 紫色强调色（#7C6CFF），大面积圆角卡片、悬浮胶囊 TabBar、
// 统一的标题 / 副标题 / 列表排版。以下常量严格对应稿子的填充色、描边与字号。

enum PMColor {
    /// 页面背景 #0A0A10
    static let background = Color(red: 0.039, green: 0.035, blue: 0.063)
    /// 卡片表面 #16151F
    static let surface = Color(red: 0.086, green: 0.078, blue: 0.122)
    /// 进度轨道 / 二级表面 #211E2C
    static let surface2 = Color(red: 0.129, green: 0.118, blue: 0.173)
    /// 强调紫 #7C6CFF
    static let accent = Color(red: 0.486, green: 0.424, blue: 1.0)
    /// 主文字 #F4F2FA
    static let textPrimary = Color(red: 0.957, green: 0.949, blue: 0.980)
    /// 次要文字 #A39FB4
    static let textSecondary = Color(red: 0.639, green: 0.624, blue: 0.706)
    /// 卡片内标题文字 #CFCBDD
    static let textTertiary = Color(red: 0.812, green: 0.796, blue: 0.867)
    /// 保留 / 成功 绿 #34D399
    static let success = Color(red: 0.204, green: 0.827, blue: 0.600)
    /// 卡片描边 white @ 0.08
    static let divider = Color.white.opacity(0.08)
    /// TabBar 胶囊底 white @ 0.06
    static let pillInactive = Color.white.opacity(0.06)
    /// 胶囊描边 white @ 0.09
    static let pillStroke = Color.white.opacity(0.09)
    /// 强调紫渐变（用于 Hero 卡片）
    static let accentGradient = LinearGradient(
        colors: [Color(red: 0.486, green: 0.424, blue: 1.0),
                 Color(red: 0.553, green: 0.478, blue: 1.0)],
        startPoint: .topLeading, endPoint: .bottomTrailing)
}

extension Font {
    /// 系统字体近似稿子中的 Noto Sans SC（中文自动回落 PingFang SC）
    static func pm(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight)
    }
}

// MARK: - 页面级排版组件

/// 主标签（Tab 根页）大标题 + 副标题
struct PMPageHeader: View {
    let title: String
    let subtitle: String?

    init(_ title: String, subtitle: String? = nil) {
        self.title = title
        self.subtitle = subtitle
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.pm(30, weight: .bold))
                .foregroundStyle(PMColor.textPrimary)
            if let subtitle {
                Text(subtitle)
                    .font(.pm(13, weight: .regular))
                    .foregroundStyle(PMColor.textSecondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20)
        .padding(.top, 8)
    }
}

/// 子页面顶部栏：返回 + 居中标题 + 右侧操作。
/// 两种右侧用法：
/// 1. 文字/图标按钮：传 `rightTitle` 或 `rightIcon` + `onRight`。
/// 2. 自定义视图（如 Menu）：用 `init(title:trailingBar:)` 构造，传入任意 View。
struct PMSubPageBar: View {
    let title: String
    var rightTitle: String? = nil
    var rightIcon: String? = nil
    var onRight: (() -> Void)? = nil
    var rightDisabled: Bool = false
    var rightDestructive: Bool = false
    /// 自定义右侧视图，nil 时使用文字/图标按钮。
    var trailingBar: AnyView?

    @Environment(\.dismiss) private var dismiss

    init(title: String,
         rightTitle: String? = nil,
         rightIcon: String? = nil,
         onRight: (() -> Void)? = nil,
         rightDisabled: Bool = false,
         rightDestructive: Bool = false) {
        self.title = title
        self.rightTitle = rightTitle
        self.rightIcon = rightIcon
        self.onRight = onRight
        self.rightDisabled = rightDisabled
        self.rightDestructive = rightDestructive
        self.trailingBar = nil
    }

    /// 用自定义视图（如 Menu）作为右侧栏的初始化器。
    init<V: View>(title: String, trailingBar: () -> V) {
        self.title = title
        self.rightTitle = nil
        self.rightIcon = nil
        self.onRight = nil
        self.rightDisabled = false
        self.rightDestructive = false
        self.trailingBar = AnyView(trailingBar())
    }

    var body: some View {
        HStack(spacing: 8) {
            Button {
                dismiss()
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(PMColor.textPrimary)
                    .frame(width: 30, height: 30)
            }
            Spacer()
            Text(title)
                .font(.pm(17, weight: .semibold))
                .foregroundStyle(PMColor.textPrimary)
                .lineLimit(1)
            Spacer()
            rightSlot
                .frame(minWidth: 44, alignment: .trailing)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    @ViewBuilder
    private var rightSlot: some View {
        if let trailingBar {
            trailingBar
        } else if (rightTitle != nil || rightIcon != nil), let onRight {
            Button {
                onRight()
            } label: {
                if let rightIcon {
                    Image(systemName: rightIcon)
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(rightDestructive ? Color.red : PMColor.textPrimary)
                } else if let rightTitle {
                    Text(rightTitle)
                        .font(.pm(15, weight: .semibold))
                        .foregroundStyle(rightDisabled
                                         ? PMColor.textSecondary
                                         : (rightDestructive ? Color.red : PMColor.accent))
                }
            }
            .disabled(rightDisabled)
        } else {
            Color.clear.frame(width: 30, height: 30)
        }
    }
}

// MARK: - 卡片与按钮

/// 统一卡片容器（表面色 #16151F，圆角 16，描边 white@0.08）
struct PMCard<Content: View>: View {
    let content: Content
    var cornerRadius: CGFloat = 16

    init(cornerRadius: CGFloat = 16, @ViewBuilder content: () -> Content) {
        self.cornerRadius = cornerRadius
        self.content = content()
    }

    var body: some View {
        content
            .background(
                PMColor.surface
                    .overlay(PMColor.divider)
            )
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(PMColor.divider, lineWidth: 1)
            )
    }
}

/// 主操作按钮（强调紫填充）
struct PMPrimaryButton: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.pm(16, weight: .medium))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .frame(height: 50)
                .background(PMColor.accent)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
    }
}

/// 次要按钮（描边 / 表面）
struct PMSecondaryButton: View {
    let title: String
    let destructive: Bool
    let action: () -> Void

    init(_ title: String, destructive: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.destructive = destructive
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.pm(15, weight: .semibold))
                .foregroundStyle(destructive ? Color.red : PMColor.textPrimary)
                .frame(maxWidth: .infinity)
                .frame(height: 44)
                .background(PMColor.surface2)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
    }
}

// MARK: - 列表行

/// 开关行（设置页）
struct PMToggleRow: View {
    let title: String
    let subtitle: String?
    @Binding var isOn: Bool

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.pm(15, weight: .semibold))
                    .foregroundStyle(PMColor.textPrimary)
                if let subtitle {
                    Text(subtitle)
                        .font(.pm(12, weight: .regular))
                        .foregroundStyle(PMColor.textSecondary)
                }
            }
            Spacer()
            Toggle("", isOn: $isOn)
                .labelsHidden()
                .tint(PMColor.accent)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
    }
}

/// 导航行（设置页）。
/// `trailingText` 用于在标题右侧显示弱化提示文案（如「v1.0」）。
struct PMNavRow: View {
    let title: String
    var trailingText: String? = nil
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Text(title)
                    .font(.pm(15, weight: .regular))
                    .foregroundStyle(PMColor.textPrimary)
                if let trailingText {
                    Spacer()
                    Text(trailingText)
                        .font(.pm(13, weight: .regular))
                        .foregroundStyle(PMColor.textSecondary)
                } else {
                    Spacer()
                }
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(PMColor.textSecondary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 13)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 导航包装

/// 用于在 iOS 16 的 NavigationStack 中以 Hashable 值驱动导航（PHAsset 本身不可 Hashable）。
struct PhotoDestination: Hashable {
    let localIdentifier: String
}

// MARK: - 公共缩略图

/// 异步加载的 PHAsset 缩略图。
/// - 参数:
///   - asset: 要展示的 PHAsset。
///   - size: 缩略图目标尺寸（pt），默认 240×240；为 0 时跳过网络请求，仅显示占位色。
struct PhotoThumbnail: View {
    let asset: PHAsset
    var size: CGFloat = 240

    @State private var image: UIImage?

    var body: some View {
        ZStack {
            PMColor.surface2
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            }
        }
        .clipped()
        .onAppear { load() }
    }

    private func load() {
        guard size > 0 else { return }
        let target = CGSize(width: size, height: size)
        PhotoLibraryManager.shared.requestThumbnail(for: asset, size: target) { img in
            self.image = img
        }
    }
}

// MARK: - 胶囊 TabBar

enum PMTab: String, CaseIterable, Identifiable {
    case album, person, scene, analysis, settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .album:   return "相册"
        case .person:  return "人物"
        case .scene:   return "场景"
        case .analysis: return "分析"
        case .settings: return "设置"
        }
    }

    var icon: String {
        switch self {
        case .album:   return "square.stack.3d.up.fill"
        case .person:  return "person.2.fill"
        case .scene:   return "mountain.2.fill"
        case .analysis: return "waveform"
        case .settings: return "gearshape.fill"
        }
    }
}

/// 悬浮胶囊 TabBar（对应稿子 TabBar 组件）
struct PMPillTabBar: View {
    @Binding var selection: PMTab

    var body: some View {
        HStack(spacing: 0) {
            ForEach(PMTab.allCases) { tab in
                Button {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.7)) {
                        selection = tab
                    }
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: tab.icon)
                            .font(.system(size: 22, weight: .medium))
                        Text(tab.title)
                            .font(.pm(10, weight: .medium))
                    }
                    .foregroundStyle(selection == tab ? Color.white : PMColor.textSecondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(
                        selection == tab
                            ? PMColor.accent
                            : Color.clear,
                        in: RoundedRectangle(cornerRadius: 26, style: .continuous)
                    )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(10)
        .background(
            ZStack {
                Color.black.opacity(0.35)
                Rectangle().fill(.ultraThinMaterial)
            }
        )
        .overlay(
            RoundedRectangle(cornerRadius: 36, style: .continuous)
                .stroke(PMColor.pillStroke, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 36, style: .continuous))
        .shadow(color: .black.opacity(0.3), radius: 20, y: 8)
    }
}

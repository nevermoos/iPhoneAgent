import SwiftUI

/// 全屏容器背景类型。
enum ContainerBackground {
    case color
    case material(Material = .ultraThinMaterial)
    case custom(Color)
}

/// 全屏容器：将「全屏背景（越安全区铺满）」与「安全区内缩内容（可读可点）」彻底分离。
///
/// 设计契约（PRD 全屏边界）：
/// - 背景 `backgroundView.ignoresSafeArea(edges: .all)` 永远铺满整屏（含状态栏 / Home 指示条 / 圆角）。
/// - 内容区由本容器**单一来源**提供水平内缩（`horizontalPadding`）；子视图禁止再叠加 `screenHorizontal`。
/// - `topInset` 控制顶部安全区：`true`（默认）保留；`false` 内容越过顶部安全区（沉浸头部用）。
/// - `contentMaxWidth` 在 regular（iPad）下封顶居中（约 720pt），compact 下铺满。
struct FullScreenContainer<Content: View>: View {
    @ViewBuilder var content: () -> Content
    var background: ContainerBackground = .color
    /// 内容水平内缩。`nil`（默认）= 响应式令牌 `Spacing.screenHorizontal`（compact 16 / regular 20，单一来源）。
    /// 传 `0` 表示贴边（沉浸页）；传具体值则固定覆盖令牌。
    var horizontalPadding: CGFloat? = nil
    /// 内容是否保留顶部安全区：`true`（默认）保留；`false` 时内容越过顶部安全区（沉浸头部用）。
    var topInset: Bool = true

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    var body: some View {
        topHandled
            .background(backgroundView.ignoresSafeArea(edges: .all))
    }

    private var insetContent: some View {
        HStack(spacing: 0) {
            content()
                .frame(maxWidth: Spacing.contentMaxWidth(horizontalSizeClass),
                       maxHeight: .infinity, alignment: .top)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .padding(.horizontal, resolvedHorizontalPadding)
    }

    @ViewBuilder
    private var topHandled: some View {
        if topInset {
            insetContent
        } else {
            insetContent.ignoresSafeArea(.container, edges: .top)
        }
    }

    private var resolvedHorizontalPadding: CGFloat {
        horizontalPadding ?? Spacing.screenHorizontal(horizontalSizeClass)
    }

    @ViewBuilder private var backgroundView: some View {
        switch background {
        case .color:
            Color.appBackground
        case .material(let m):
            Color.clear.background(m)
        case .custom(let c):
            c
        }
    }
}

// MARK: - 容器 / 导航栏修饰符

extension View {
    /// 将当前视图背景铺满全屏（越过所有安全区）。
    func fullScreenBackground(_ background: ContainerBackground = .color) -> some View {
        switch background {
        case .color:
            return AnyView(self.background(Color.appBackground.ignoresSafeArea(edges: .all)))
        case .material(let m):
            return AnyView(self.background(m))
        case .custom(let c):
            return AnyView(self.background(c.ignoresSafeArea(edges: .all)))
        }
    }

    /// 沉浸式导航栏：隐藏系统导航栏背景，露出下方全屏容器背景。
    func immersiveToolbar() -> some View {
        self.toolbarBackground(.hidden, for: .navigationBar)
    }
}

// MARK: - Hero 命名空间环境

private struct HeroNamespaceHolder {
    @Namespace var value
}

private struct HeroNamespaceKey: EnvironmentKey {
    /// 默认命名空间（仅作未注入时的安全回退；library 栈根会用 `@Namespace` 注入真实值）。
    static let defaultValue: Namespace.ID = HeroNamespaceHolder().value
}

extension EnvironmentValues {
    /// Hero 转场共享的 `Namespace.ID`，由 library 栈根（`@Namespace`）注入，子视图自动继承。
    var heroNamespace: Namespace.ID {
        get { self[HeroNamespaceKey.self] }
        set { self[HeroNamespaceKey.self] = newValue }
    }
}

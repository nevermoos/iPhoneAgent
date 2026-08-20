import SwiftUI

extension View {
    /// 卡片样式：表面色 + 圆角 + 可选阴影。
    func appCard(background: Color = .appSurface,
                 radius: CGFloat = Radius.lg,
                 elevation: Elevation = .floating) -> some View {
        self
            .padding(Spacing.md)
            .background(background, in: RoundedRectangle(cornerRadius: radius))
            .appShadow(elevation)
    }

    /// 胶囊按钮外观（仅样式，行为由调用方绑定）。
    func appPillButton(background: Color = .appPrimary,
                       foreground: Color = .appOnPrimary) -> some View {
        self
            .font(.headline)
            .padding(.vertical, Spacing.sm)
            .padding(.horizontal, Spacing.lg)
            .background(background, in: Capsule())
            .foregroundStyle(foreground)
    }

    /// 表面容器：直接铺一层表面色（不额外内缩）。
    func appSurface(radius: CGFloat = Radius.lg,
                    background: Color = .appSurface) -> some View {
        self.background(background, in: RoundedRectangle(cornerRadius: radius))
    }

    /// 阴影修饰符：阴影色统一为 `Color.black`。
    func appShadow(_ elevation: Elevation) -> some View {
        let s = elevation.shadow
        return self.shadow(color: .black.opacity(s.opacity), radius: s.radius, y: s.y)
    }

    /// 统一转场：淡入 + 轻微缩放，配合 `withAnimation(AppMotion.spring)` 使用。
    func appTransition() -> some View {
        self.transition(.opacity.combined(with: .scale(scale: 0.96)))
    }

    /// 条件应用 Hero `matchedGeometryEffect`：`matchedID` 为 `nil` 时原样返回。
    @ViewBuilder
    func matchedHero(_ id: String?, in namespace: Namespace.ID) -> some View {
        if let id {
            self.matchedGeometryEffect(id: id, in: namespace)
        } else {
            self
        }
    }
}

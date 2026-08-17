// iPhoneAgent · UI Layer
// 玻璃药丸样式：半透明材质 + 细描边，营造端侧 AI 的轻盈质感。
// 使用 .ultraThinMaterial（iOS 15+）而非 iOS 26 的 glassBackgroundEffect，
// 以兼容 iOS 17 部署目标。参考 Noema 的 GlassPillStyle。

import SwiftUI

struct GlassPill: ViewModifier {
    let cornerRadius: CGFloat

    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        #if os(iOS)
        content
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(.ultraThinMaterial)
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(
                        Color.white.opacity(colorScheme == .dark ? 0.16 : 0.55),
                        lineWidth: 0.8
                    )
            )
            .shadow(
                color: Color.black.opacity(colorScheme == .dark ? 0.28 : 0.08),
                radius: 14, x: 0, y: 8
            )
        #else
        content
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(Color(.secondarySystemBackground))
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(Color.primary.opacity(0.14), lineWidth: 0.8)
            )
        #endif
    }
}

extension View {
    /// 应用玻璃药丸背景。
    func glassPill(cornerRadius: CGFloat = 18) -> some View {
        modifier(GlassPill(cornerRadius: cornerRadius))
    }
}

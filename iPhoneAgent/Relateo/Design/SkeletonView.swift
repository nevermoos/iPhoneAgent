import SwiftUI

/// 骨架屏占位（P2）：圆角闪烁块，用于加载态占位。
struct SkeletonView: View {
    var shape: SkeletonShape = .roundedRectangle
    var size: CGSize?

    enum SkeletonShape {
        case roundedRectangle
        case circle
    }

    @State private var isAnimating = false

    var body: some View {
        Color.appSecondary
            .frame(width: size?.width, height: size?.height)
            .clipShape(clipShape)
            .opacity(isAnimating ? 0.5 : 1.0)
            .animation(.easeInOut(duration: 0.9).repeatForever(), value: isAnimating)
            .onAppear { isAnimating = true }
    }

    private var clipShape: some Shape {
        switch shape {
        case .roundedRectangle:
            AnyShape(RoundedRectangle(cornerRadius: Radius.md))
        case .circle:
            AnyShape(Circle())
        }
    }
}

/// 类型擦除的 `Shape`，便于在条件分支中返回统一的 `Shape` 类型。
struct AnyShape: Shape {
    private let pathBuilder: @Sendable (CGRect) -> Path
    init<S: Shape>(_ shape: S) {
        self.pathBuilder = { rect in shape.path(in: rect) }
    }
    func path(in rect: CGRect) -> Path { pathBuilder(rect) }
}

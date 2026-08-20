import SwiftUI

/// relateo 设计系统入口与文档索引。
///
/// 设计系统仅承载视觉令牌与视图修饰符，不触碰任何业务逻辑、数据模型或服务。
/// 对外通过以下命名空间访问：
/// - 色彩：`Color.appPrimary` … `Color.appScrim`
/// - 间距 / 圆角 / 阴影：`Spacing` / `Radius` / `Elevation`
/// - 排版：`AppTextStyle` + `Text.appStyle(_:)`
/// - 容器：`FullScreenContainer` + `.fullScreenBackground()` / `.immersiveToolbar()`
/// - 修饰符：`.appCard()` / `.appPillButton()` / `.appSurface()` / `.appShadow(_:)` / `.appTransition()`
/// - 动效：`AppMotion.spring` / `AppMotion.interactive`
/// - Hero 转场：`HeroNamespaceKey` + `EnvironmentValues.heroNamespace`
enum DesignSystem {
    /// 设计系统语义版本。
    static let version = "1.0"
}

/// 全局统一动效曲线（无状态枚举，Swift 6 安全）。
enum AppMotion {
    /// 默认弹簧转场：用于视图出现 / 消失、列表切换、Hero 形变。
    static let spring = Animation.spring(response: 0.38, dampingFraction: 0.82, blendDuration: 0.2)
    /// 交互动效：用于按钮、手势反馈等更紧致的弹簧。
    static let interactive = Animation.interactiveSpring(response: 0.4, dampingFraction: 0.85, blendDuration: 0.2)
    /// 更紧致的「干脆」弹簧：列表增删、开关、筛选切换。
    static let snappy = Animation.spring(response: 0.28, dampingFraction: 0.90, blendDuration: 0.15)
    /// 带轻微回弹的「活泼」弹簧：Hero 形变、卡片出现。
    static let bouncy = Animation.spring(response: 0.45, dampingFraction: 0.72, blendDuration: 0.25)
    /// 柔顺长弹簧：深层页面转场、大块内容出现。
    static let smooth = Animation.spring(response: 0.50, dampingFraction: 0.95, blendDuration: 0.30)

    /// Reduce Motion 感知（Q3 仅跟随系统）：开启时返回 `nil`（实质无动效），否则返回 base。
    ///
    /// 统一调用约定：
    ///   `withAnimation(AppMotion.for(reduce: reduceMotion, base: .bouncy)) { ... }`
    static func `for`(reduce: Bool, base: Animation = AppMotion.spring) -> Animation? {
        reduce ? nil : base
    }
}

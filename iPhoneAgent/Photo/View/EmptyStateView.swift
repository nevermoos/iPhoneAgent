import SwiftUI

/// iOS 16 兼容的空状态视图（替代 iOS 17 才引入的 ContentUnavailableView）。
/// 暗色卡片风格，与设计系统保持一致。
struct EmptyStateView: View {
    let icon: String
    let title: String
    let message: String

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 42, weight: .light))
                .foregroundStyle(PMColor.textSecondary)
            Text(title)
                .font(.pm(17, weight: .semibold))
                .foregroundStyle(PMColor.textPrimary)
            Text(message)
                .font(.pm(13, weight: .regular))
                .foregroundStyle(PMColor.textSecondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 260)
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

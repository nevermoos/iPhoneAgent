import SwiftUI

/// 权限被拒绝引导页：提示并跳转系统设置。
struct PermissionDeniedView: View {
    let kind: RelateoPermissionKind

    var body: some View {
        FullScreenContainer(content: {
            VStack(spacing: Spacing.lg) {
                Image(systemName: "lock.shield.fill")
                    .font(.system(size: 48))
                    .foregroundStyle(Color.appDanger)
                Text("\(kind == .photos ? "相册" : "通讯录")权限被拒绝")
                    .appStyle(.headline)
                Text("relateo 需要该权限才能继续。请在系统设置中开启后返回。")
                    .appStyle(.subheadline)
                    .foregroundStyle(Color.appTextSecondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, Spacing.lg)
                Button(action: openSettings) {
                    Text("去设置")
                        .frame(maxWidth: .infinity)
                        .appPillButton()
                }
                .buttonStyle(.plain)
                .padding(.horizontal, Spacing.lg)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }, horizontalPadding: nil)
    }

    private func openSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) {
            UIApplication.shared.open(url)
        }
    }
}

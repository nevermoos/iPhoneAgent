import SwiftUI
import SwiftData

/// 相册人脸聚类导入页：申请权限 → 扫描 → 聚类 → 跳转结果命名。
struct PhotoImportView: View {
    @Environment(RelateoEnvironment.self) private var env
    /// Add Tab 的导航栈，聚类完成后将结果页推入其中。
    @Binding var path: NavigationPath
    @StateObject private var viewModel = PhotoImportViewModel()

    var body: some View {
        FullScreenContainer(content: {
            Group {
                switch viewModel.status {
                case .idle, .requestingPermission:
                    VStack(spacing: Spacing.sm) {
                        ProgressView()
                        Text("正在申请相册权限…")
                            .foregroundStyle(Color.appTextSecondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                case .clustering:
                    LoadingOverlay(isShowing: true,
                                   title: "正在扫描人脸并聚类…")
                case .done:
                    VStack(spacing: Spacing.sm) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 42))
                            .foregroundStyle(Color.appSuccess)
                        Text("已识别 \(viewModel.clusters.count) 组，正在跳转…")
                            .foregroundStyle(Color.appTextSecondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                case .failed:
                    failureView
                }
            }
        }, background: .custom(Color.appSurface))
        .immersiveToolbar()
        .navigationTitle("相册人脸聚类")
        .task {
            await viewModel.startClustering(permissionService: env.permissionService,
                                            faceClusterService: env.faceClusterService)
            if viewModel.status == .done {
                pushResult()
            }
        }
        .relateoErrorAlert(message: $viewModel.errorMessage)
    }

    /// 聚类完成后将结果页推入 Add Tab 的导航栈（与 WeChatOCR / 通讯录导入保持一致）。
    private func pushResult() {
        path.append(Route.photoClusterResult(viewModel.clusters))
    }

    private var failureView: some View {
        VStack(spacing: Spacing.lg) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 42))
                .foregroundStyle(Color.appDanger)
            if viewModel.isPermissionDenied {
                PermissionDeniedView(kind: .photos)
            } else {
                Text(viewModel.errorMessage ?? "处理失败")
                    .foregroundStyle(Color.appTextPrimary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, Spacing.lg)
                Button("重试") {
                    Task {
                        await viewModel.startClustering(permissionService: env.permissionService,
                                                        faceClusterService: env.faceClusterService)
                        if viewModel.status == .done { pushResult() }
                    }
                }
                .padding(Spacing.md)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

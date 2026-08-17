// iPhoneAgent · UI Layer
// 单模型行：下载按钮 / 进度条 + 取消 / 失败重试。

import SwiftUI

struct ModelDownloadRow: View {
    let item: ModelCatalogItem
    @ObservedObject var model = AppEnvironment.shared.modelManager

    private var progress: DownloadProgress? { model.progress[item.id] }

    private static let byteFormatter: ByteCountFormatter = {
        let f = ByteCountFormatter()
        f.countStyle = .file
        return f
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.spacing / 2) {
            HStack(alignment: .center, spacing: 10) {
                Image(systemName: "cpu")
                    .foregroundStyle(Theme.accent)
                    .frame(width: 22)
                Text(item.displayName)
                    .font(.headline)
                    .foregroundStyle(Theme.textPrimary)
                Spacer()
                actionButton
            }

            Text("\(item.quantization) · ≈\(Self.byteFormatter.string(fromByteCount: item.sizeBytes))")
                .font(Theme.fontCaption)
                .foregroundStyle(Theme.textSecondary)

            Text(item.minDeviceNote)
                .font(Theme.fontCaption)
                .foregroundStyle(Theme.textSecondary)

            if let p = progress, p.state == .downloading || p.state == .fetchingList {
                if p.totalBytes > 0, p.fraction > 0 {
                    ProgressView(value: p.fraction) {
                        EmptyView()
                    } currentValueLabel: {
                        Text("\(Int(p.fraction * 100))%")
                            .font(Theme.fontCaption)
                            .foregroundStyle(Theme.textSecondary)
                    }
                } else {
                    VStack(alignment: .leading, spacing: 2) {
                        ProgressView()
                            .progressViewStyle(.linear)
                        Text(p.state == .fetchingList ? "正在测速并获取文件清单…" : "正在连接下载服务器…")
                            .font(Theme.fontCaption)
                            .foregroundStyle(Theme.textSecondary)
                    }
                }
            }

            if case .failed(let message) = progress?.state {
                Text("下载失败：\(message)")
                    .font(Theme.fontCaption)
                    .foregroundStyle(.red)
            }
        }
        .padding(14)
        .background(
            Theme.surface,
            in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
        )
    }

    @ViewBuilder
    private var actionButton: some View {
        switch progress?.state {
        case .downloading, .fetchingList:
            Button("取消") { model.cancelDownload(item.id) }
                .foregroundStyle(Theme.accent)
        case .failed:
            Button("重试") { model.retryDownload(item.id) }
                .foregroundStyle(Theme.accent)
        case .completed, .none:
            if model.isDownloaded(item.id) {
                Text("已下载")
                    .font(Theme.fontCaption)
                    .foregroundStyle(Theme.textSecondary)
            } else {
                Button("下载") { model.startDownload(item) }
                    .foregroundStyle(Theme.accent)
            }
        default:
            Button("下载") { model.startDownload(item) }
                .foregroundStyle(Theme.accent)
        }
    }
}

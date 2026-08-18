// iPhoneAgent · UI Layer
// 单模型行（设计稿 06 / 07）：下载按钮（强调色胶囊）→ 下载中显示进度条 + 剩余时间 + 取消。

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
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 12) {
                IconTile(systemName: "cpu", tint: Theme.accent)
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.displayName)
                        .font(Theme.fontHeadline)
                        .foregroundStyle(Theme.textPrimary)
                    Text("\(item.quantization) · ≈\(Self.byteFormatter.string(fromByteCount: item.sizeBytes))")
                        .font(Theme.fontCaption)
                        .foregroundStyle(Theme.textSecondary)
                }
                Spacer(minLength: 0)
                actionButton
            }

            if let note = item.minDeviceNote, !note.isEmpty {
                Text(note)
                    .font(Theme.fontCaption2)
                    .foregroundStyle(Theme.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let p = progress, p.state == .downloading || p.state == .fetchingList {
                progressBlock(p)
            }

            if case .failed(let message) = progress?.state {
                HStack {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(Theme.danger)
                    Text("下载失败：\(message)")
                        .font(Theme.fontCaption)
                        .foregroundStyle(Theme.danger)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14)
        .surfaceCard(radius: Theme.radiusCard, elevation: .card)
    }

    // MARK: - 动作按钮

    @ViewBuilder
    private var actionButton: some View {
        switch progress?.state {
        case .downloading, .fetchingList:
            EmptyView()
        case .failed:
            Button { model.retryDownload(item.id) } label: {
                Text("重试")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 9)
                    .background(Theme.accentSoft, in: Capsule())
            }
        case .completed, .none:
            if model.isDownloaded(item.id) {
                Text("已下载")
                    .font(Theme.fontCaption)
                    .foregroundStyle(Theme.textSecondary)
            } else {
                Button { model.startDownload(item) } label: {
                    Text("下载")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 9)
                        .background(Theme.accent, in: Capsule())
                }
            }
        default:
            Button { model.startDownload(item) } label: {
                Text("下载")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 9)
                    .background(Theme.accent, in: Capsule())
            }
        }
    }

    // MARK: - 进度块（设计稿 07）

    private func progressBlock(_ p: DownloadProgress) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(p.state == .fetchingList && p.fraction <= 0 ? "正在测速并获取文件清单…" : "下载中…")
                    .font(Theme.fontCaption)
                    .foregroundStyle(Theme.textSecondary)
                Spacer()
                if p.fraction > 0 {
                    Text("\(Int(p.fraction * 100))%")
                        .font(Theme.fontCaption)
                        .foregroundStyle(Theme.textSecondary)
                }
            }

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Theme.quietSurface)
                    Capsule()
                        .fill(Theme.accent)
                        .frame(width: max(0, geo.size.width * CGFloat(p.fraction)))
                }
            }
            .frame(height: 6)

            if let eta = etaText(p) {
                Text(eta)
                    .font(Theme.fontCaption2)
                    .foregroundStyle(Theme.textTertiary)
            }

            Button { model.cancelDownload(item.id) } label: {
                Text("取消下载")
                    .font(Theme.fontCaption)
                    .foregroundStyle(Theme.danger)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Theme.dangerTint, in: Capsule())
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func etaText(_ p: DownloadProgress) -> String? {
        guard p.state == .downloading, p.fraction > 0, p.fraction < 1 else { return nil }
        let remaining = Double(p.totalBytes) * (1 - p.fraction)
        let speed = p.speedBytesPerSec
        guard speed > 0 else { return nil }
        let secs = remaining / speed
        if secs < 60 { return "预计剩余约 \(Int(secs)) 秒" }
        return "预计剩余约 \(Int(secs / 60)) 分钟"
    }
}

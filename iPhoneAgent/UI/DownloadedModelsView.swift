// iPhoneAgent · UI Layer
// 已下载模型管理（设计稿 08）：占用 / 启用 / 删除，使用设计稿卡片样式。

import SwiftUI

struct DownloadedModelsView: View {
    @ObservedObject var model = AppEnvironment.shared.modelManager
    @State private var errorMessage: String?
    @State private var pendingDelete: DownloadedModel?

    private static let byteFormatter: ByteCountFormatter = {
        let f = ByteCountFormatter()
        f.countStyle = .file
        return f
    }()

    var body: some View {
        List {
            Section {
                introCard
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 4, leading: 20, bottom: 10, trailing: 20))
            }

            Section {
                if model.downloaded.isEmpty {
                    Text("还没有已下载的模型")
                        .font(Theme.fontCaption)
                        .foregroundStyle(Theme.textSecondary)
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 7, leading: 20, bottom: 7, trailing: 20))
                }
                ForEach(model.downloaded) { dm in
                    modelCard(dm)
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 7, leading: 20, bottom: 7, trailing: 20))
                }
            } header: { SectionHeader(title: "已下载模型") }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle("已下载模型")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .alert("启用失败", isPresented: Binding(get: { errorMessage != nil },
                                               set: { if !$0 { errorMessage = nil } })) {
            Button("确定", role: .cancel) { errorMessage = nil }
        } message: {
            Text(errorMessage ?? "")
        }
        .alert("删除模型", isPresented: Binding(get: { pendingDelete != nil },
                                                set: { if !$0 { pendingDelete = nil } })) {
            Button("取消", role: .cancel) { pendingDelete = nil }
            Button("删除", role: .destructive) {
                if let dm = pendingDelete {
                    do { try model.delete(dm.id) }
                    catch { errorMessage = error.localizedDescription }
                }
                pendingDelete = nil
            }
        } message: {
            if let dm = pendingDelete {
                Text("确定要删除「\(dm.directoryName)」吗？删除后需要重新下载。")
            }
        }
    }

    private var introCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("已下载的模型将在设备本地运行，可随时启用或移除。")
                .font(Theme.fontCaption)
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            if let notice = model.notice {
                Text(notice)
                    .font(Theme.fontCaption2)
                    .foregroundStyle(Theme.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14)
        .surfaceCard(radius: 14, elevation: .card)
    }

    private func modelCard(_ dm: DownloadedModel) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                IconTile(systemName: "internaldrive", tint: Theme.accent)
                VStack(alignment: .leading, spacing: 3) {
                    Text(dm.directoryName)
                        .font(Theme.fontHeadline)
                        .foregroundStyle(Theme.textPrimary)
                    Text(Self.byteFormatter.string(fromByteCount: dm.sizeBytes))
                        .font(Theme.fontCaption)
                        .foregroundStyle(Theme.textSecondary)
                }
                Spacer(minLength: 0)
                StatusPill(
                    text: dm.isEnabled ? "已启用" : "已停用",
                    foreground: dm.isEnabled ? Theme.success : Theme.textSecondary,
                    background: dm.isEnabled ? Theme.successTint : Theme.quietSurface,
                    dot: dm.isEnabled ? Theme.success : nil
                )
            }

            Divider()
                .background(Theme.divider)

            HStack(spacing: 12) {
                Button(role: .destructive) {
                    pendingDelete = dm
                } label: {
                    Label("删除", systemImage: "trash")
                        .font(Theme.fontCaption)
                        .foregroundStyle(Theme.danger)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(Theme.dangerTint, in: Capsule())
                }

                Spacer(minLength: 0)

                Toggle(isOn: Binding(
                    get: { dm.isEnabled },
                    set: { on in
                        if on {
                            do { try model.enable(dm.id) }
                            catch { errorMessage = error.localizedDescription }
                        } else {
                            model.disable(dm.id)
                        }
                    }
                )) {
                    Text(dm.isEnabled ? "已启用" : "已停用")
                        .font(Theme.fontCaption)
                        .foregroundStyle(Theme.textSecondary)
                }
                .tint(Theme.accent)
                .labelsHidden()
            }
        }
        .padding(14)
        .surfaceCard(radius: Theme.radiusCard, elevation: .card)
    }
}

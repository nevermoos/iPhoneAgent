// iPhoneAgent · UI Layer
// 已下载模型管理：占用 / 启用 / 删除 + 当前引擎展示。

import SwiftUI

struct DownloadedModelsView: View {
    // 共享单例由 AppEnvironment 持有，视图只负责观察，必须用 @ObservedObject
    // 而非 @StateObject（@StateObject 会错误地让本视图“拥有”该单例，
    // 导致导航/重渲染时已下载列表的发布更新不可靠，表现为模型“消失”）。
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
            Section("当前引擎") {
                HStack {
                    Text("引擎")
                    Spacer()
                    Text(AppEnvironment.shared.effectiveEngineStatus.displayName)
                        .foregroundStyle(Theme.textSecondary)
                }
                if !EngineSettings.shared.appleAvailable,
                   EngineSettings.shared.active == .apple {
                    Text("当前设备不支持 Apple 端侧模型，请选择一个已下载的本地模型作为推理引擎。")
                        .font(Theme.fontCaption)
                        .foregroundStyle(Theme.textSecondary)
                } else if let notice = model.notice {
                    Text(notice)
                        .font(Theme.fontCaption)
                        .foregroundStyle(Theme.textSecondary)
                }
            }

            Section("已下载模型") {
                if model.downloaded.isEmpty {
                    Text("还没有已下载的模型")
                        .font(Theme.fontCaption)
                        .foregroundStyle(Theme.textSecondary)
                }
                ForEach(model.downloaded) { dm in
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Image(systemName: "internaldrive")
                                .foregroundStyle(Theme.accent)
                                .frame(width: 22)
                            Text(dm.directoryName)
                                .font(.headline)
                                .foregroundStyle(Theme.textPrimary)
                            Spacer()
                            if dm.isEnabled {
                Label("已启用", systemImage: "checkmark.circle.fill")
                                    .font(Theme.fontCaption)
                                    .foregroundStyle(Theme.accent)
                            }
                        }
                        Text(Self.byteFormatter.string(fromByteCount: dm.sizeBytes))
                            .font(Theme.fontCaption)
                            .foregroundStyle(Theme.textSecondary)

                        // 启用 / 禁用 与 删除 分两行，避免误触删除。
                        HStack(spacing: Theme.spacing) {
                            if dm.isEnabled {
                                Button {
                                    model.disable(dm.id)
                                } label: {
                                    Label("禁用", systemImage: "stop.circle")
                                        .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.bordered)
                                .tint(Theme.textSecondary)
                            } else {
                                Button {
                                    do { try model.enable(dm.id) }
                                    catch { errorMessage = error.localizedDescription }
                                } label: {
                                    Label("启用", systemImage: "play.circle.fill")
                                        .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(Theme.accent)
                            }
                        }

                        Button(role: .destructive) {
                            pendingDelete = dm
                        } label: {
                            Label("删除模型", systemImage: "trash")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                    }
                    .padding(14)
                    .background(
                        Theme.surface,
                        in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
                    )
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12))
                }
            }
        }
        .listStyle(.plain)
        .navigationTitle("已下载模型")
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
}

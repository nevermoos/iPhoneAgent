// iPhoneAgent · UI Layer
// 已下载模型管理：占用 / 启用 / 删除 + 当前引擎展示。

import SwiftUI

struct DownloadedModelsView: View {
    // 共享单例由 AppEnvironment 持有，视图只负责观察，必须用 @ObservedObject
    // 而非 @StateObject（@StateObject 会错误地让本视图“拥有”该单例，
    // 导致导航/重渲染时已下载列表的发布更新不可靠，表现为模型“消失”）。
    @ObservedObject var model = AppEnvironment.shared.modelManager
    @State private var errorMessage: String?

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
                    Text(EngineSettings.shared.selected.displayName)
                        .foregroundStyle(Theme.textSecondary)
                }
                if !EngineSettings.shared.appleAvailable,
                   EngineSettings.shared.selected == .apple {
                    Text("当前设备不支持 Apple 端侧模型，已自动回退到演示引擎。")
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
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Image(systemName: "internaldrive")
                                .foregroundStyle(Theme.accent)
                                .frame(width: 22)
                            Text(dm.directoryName)
                                .font(.headline)
                                .foregroundStyle(Theme.textPrimary)
                            Spacer()
                            if dm.isEnabled {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(Theme.accent)
                            }
                        }
                        Text(Self.byteFormatter.string(fromByteCount: dm.sizeBytes))
                            .font(Theme.fontCaption)
                            .foregroundStyle(Theme.textSecondary)

                        HStack(spacing: Theme.spacing) {
                            if dm.isEnabled {
                                Button("已启用") { model.disable(dm.id) }
                                    .foregroundStyle(Theme.accent)
                            } else {
                                Button("启用") {
                                    do { try model.enable(dm.id) }
                                    catch { errorMessage = error.localizedDescription }
                                }
                                .foregroundStyle(Theme.accent)
                            }
                            Button("删除", role: .destructive) { try? model.delete(dm.id) }
                        }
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
    }
}

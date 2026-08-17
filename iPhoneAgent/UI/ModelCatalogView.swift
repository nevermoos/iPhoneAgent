// iPhoneAgent · UI Layer
// 模型目录（可下载）+ 已下载入口。

import SwiftUI

struct ModelCatalogView: View {
    @ObservedObject var model = AppEnvironment.shared.modelManager

    var body: some View {
        List {
            Section {
                Text("所有模型均在本机下载与推理，下载完成后无需联网即可使用。")
                    .font(Theme.fontCaption)
                    .foregroundStyle(Theme.textSecondary)
            }

            ForEach(ModelCatalog.providers, id: \.provider.id) { group in
                Section(group.provider.displayName) {
                    ForEach(group.models) { item in
                        ModelDownloadRow(item: item)
                            .listRowSeparator(.hidden)
                            .listRowInsets(EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12))
                    }
                }
            }

            Section("已下载") {
                NavigationLink {
                    DownloadedModelsView()
                } label: {
                    HStack {
                        Label {
                            Text("管理已下载模型")
                                .foregroundStyle(Theme.textPrimary)
                        } icon: {
                            Image(systemName: "internaldrive")
                                .foregroundStyle(Theme.accent)
                        }
                        Spacer()
                        Text("\(model.downloaded.count)")
                            .foregroundStyle(Theme.textSecondary)
                    }
                }
            }
        }
        .listStyle(.plain)
        .navigationTitle("本地模型")
    }
}

// iPhoneAgent · UI Layer
// 模型目录（可下载）+ 已下载入口。

import SwiftUI

struct ModelCatalogView: View {
    @StateObject var model = AppEnvironment.shared.modelManager

    var body: some View {
        List {
            Section("可下载") {
                ForEach(model.catalog) { item in
                    ModelDownloadRow(item: item)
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
        .navigationTitle("本地模型")
    }
}

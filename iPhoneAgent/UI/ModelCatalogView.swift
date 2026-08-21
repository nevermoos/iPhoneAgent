// iPhoneAgent · UI Layer
// 本地模型目录（设计稿 06）：介绍卡 + 按供应商分组的模型卡片。

import SwiftUI

struct ModelCatalogView: View {
    var body: some View {
        List {
            Section {
                introCard
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 4, leading: 20, bottom: 10, trailing: 20))
            }

            ForEach(ModelCatalog.providers, id: \.provider.id) { group in
                Section {
                    ForEach(group.models) { item in
                        ModelDownloadRow(item: item)
                            .listRowSeparator(.hidden)
                            .listRowBackground(Color.clear)
                            .listRowInsets(EdgeInsets(top: 7, leading: 20, bottom: 7, trailing: 20))
                    }
                } header: { SectionHeader(title: group.provider.displayName) }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle("本地模型")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
    }

    private var introCard: some View {
        HStack(spacing: 12) {
            IconTile(systemName: "cpu", tint: Theme.accent, size: 36, iconSize: 18, radius: 10)
            Text("下载并管理本地推理模型，全部在设备端运行，无需联网。")
                .font(Theme.fontCaption)
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(14)
        .surfaceCard(radius: 14, elevation: .card)
    }
}

// iPhoneAgent · UI Layer
// 设置页外壳：本地模型分组 + 预留关于 / 隐私占位。

import SwiftUI

struct SettingsView: View {
    var body: some View {
        List {
            Section("本地模型") {
                NavigationLink {
                    ModelCatalogView()
                } label: {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("管理 Gemma 4 本地模型下载")
                                .foregroundStyle(Theme.textPrimary)
                            Text("下载、启用与管理端侧推理模型")
                                .font(Theme.fontCaption)
                                .foregroundStyle(Theme.textSecondary)
                        }
                    } icon: {
                        Image(systemName: "cpu")
                            .foregroundStyle(Theme.accent)
                    }
                }
            }

            Section("关于") {
                HStack {
                    Text("版本")
                    Spacer()
                    Text("1.0")
                        .foregroundStyle(Theme.textSecondary)
                }
                NavigationLink("隐私") {
                    Text("本应用优先在设备本地完成分析与推理，健康与照片数据不会上传云端。")
                        .padding(Theme.spacing)
                        .navigationTitle("隐私")
                }
            }
        }
        .navigationTitle("设置")
    }
}

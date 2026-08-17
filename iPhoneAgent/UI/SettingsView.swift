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

            Section("推理引擎") {
                Picker("当前引擎", selection: Binding(
                    get: { EngineSettings.shared.selected },
                    set: { EngineSettings.shared.selected = $0 }
                )) {
                    ForEach(EngineSelection.allCases) { sel in
                        Text(sel.displayName).tag(sel)
                    }
                }
                .pickerStyle(.inline)

                if !EngineSettings.shared.appleAvailable {
                    Text("提示：Apple 端侧模型需要 iOS 26 且开启 Apple Intelligence；当前将回退到演示引擎。")
                        .font(Theme.fontCaption)
                        .foregroundStyle(Theme.textSecondary)
                }
            }

            Section("本地数据") {
                NavigationLink {
                    PermissionsView()
                } label: {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("数据权限（健康 / 照片 / 位置）")
                                .foregroundStyle(Theme.textPrimary)
                            Text("授予后本地 AI 才能分析端侧数据")
                                .font(Theme.fontCaption)
                                .foregroundStyle(Theme.textSecondary)
                        }
                    } icon: {
                        Image(systemName: "lock.shield")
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

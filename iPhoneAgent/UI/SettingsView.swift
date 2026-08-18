// iPhoneAgent · UI Layer
// 设置页：本地模型 / 推理引擎（含生效状态与 MLX 接入提示）/ 本地数据 / 外观 / 关于。

import SwiftUI

/// 外观偏好（系统/浅色/深色），持久化于 UserDefaults。
enum AppearanceMode: String, CaseIterable, Identifiable {
    case system, light, dark
    var id: String { rawValue }
    var displayName: String {
        switch self {
        case .system: return "跟随系统"
        case .light: return "浅色"
        case .dark: return "深色"
        }
    }
    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

struct SettingsView: View {
    @AppStorage("appearance") private var appearanceRaw = AppearanceMode.system.rawValue
    private var appearance: AppearanceMode {
        get { AppearanceMode(rawValue: appearanceRaw) ?? .system }
        set { appearanceRaw = newValue.rawValue }
    }

    private var engineStatus: EngineStatus { AppEnvironment.shared.effectiveEngineStatus }

    var body: some View {
        List {
            Section("本地模型") {
                NavigationLink {
                    ModelCatalogView()
                } label: {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("管理本地模型下载")
                                .foregroundStyle(Theme.textPrimary)
                            Text("下载、启用与管理端侧推理模型（MLX 4-bit）")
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
                Picker("选择引擎", selection: Binding(
                    get: { EngineSettings.shared.selected },
                    set: { EngineSettings.shared.selected = $0 }
                )) {
                    ForEach(EngineSelection.allCases) { sel in
                        Text(sel.displayName).tag(sel)
                    }
                }
                .pickerStyle(.inline)

                // 生效引擎状态（可能因回退而与选择不同）
                HStack(spacing: 8) {
                    Circle()
                        .fill(engineStatus.isFallback ? Theme.warning : Theme.success)
                        .frame(width: 8, height: 8)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(engineStatus.isFallback ? "生效：\(engineStatus.displayName)（回退）" : "生效：\(engineStatus.displayName)")
                            .font(Theme.fontSubheadline)
                            .foregroundStyle(Theme.textPrimary)
                        if case .fallback(_, let reason) = engineStatus {
                            Text(reason)
                                .font(Theme.fontCaption2)
                                .foregroundStyle(Theme.textTertiary)
                        }
                    }
                }

                if !isMLXLinked {
                    Label {
                        Text("MLX 包未链接：选择 Gemma 引擎需在 Xcode 添加 mlx-swift-lm 包并勾选 MLXLLM/MLXLMCommon。未链接前 Gemma 将回退到 Apple 端侧或演示引擎。")
                            .font(Theme.fontCaption)
                            .foregroundStyle(Theme.textSecondary)
                    } icon: {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(Theme.warning)
                    }
                }

                if !EngineSettings.shared.appleAvailable {
                    Label {
                        Text("Apple 端侧模型需 iOS 26+ 并开启 Apple Intelligence。")
                            .font(Theme.fontCaption)
                            .foregroundStyle(Theme.textSecondary)
                    } icon: {
                        Image(systemName: "info.circle")
                            .foregroundStyle(Theme.textTertiary)
                    }
                }
            }

            Section("外观") {
                Picker("配色", selection: Binding(
                    get: { appearanceRaw },
                    set: { appearanceRaw = $0 }
                )) {
                    ForEach(AppearanceMode.allCases) { mode in
                        Text(mode.displayName).tag(mode.rawValue)
                    }
                }
                .pickerStyle(.segmented)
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

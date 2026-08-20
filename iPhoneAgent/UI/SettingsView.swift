// iPhoneAgent · UI Layer
// 设置（设计稿 04）：居中标题「设置」、分组白色卡片行，保留推理引擎 / 外观 /
// 数据权限 / 本地模型等全部功能。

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
    /// 思考模式开关（默认关闭）。
    /// 无论开关是否开启，端侧推理输出都不显示思考过程（引擎层 ThinkFilter 会过滤
    /// `⚙Input`...`</thought>` 区块，UI 直接呈现最终答案）。开关仅控制是否让模型
    /// 生成思考内容：关闭 → 注入 `/no_think` 让模型尽量不生成 thinking（更省时省显存）；
    /// 开启 → 让模型自由思考（可能更准确），但 UI 仍不显示思考过程。
    @AppStorage("thinkingEnabled") private var thinkingEnabled = false
    private var appearance: AppearanceMode {
        get { AppearanceMode(rawValue: appearanceRaw) ?? .system }
        set { appearanceRaw = newValue.rawValue }
    }

    private var engineStatus: EngineStatus { AppEnvironment.shared.effectiveEngineStatus }
    private let modelManager = ModelManager.shared

    private var activeBinding: Binding<ActiveEngine> {
        Binding(
            get: {
                // 优先显示「已启用」的本地模型，避免 picker 与开关不同步。
                if let enabled = modelManager.enabledModelID,
                   modelManager.isDownloaded(enabled) {
                    return .local(modelID: enabled)
                }
                return EngineSettings.shared.active
            },
            set: { newValue in
                EngineSettings.shared.active = newValue
                switch newValue {
                case .apple:
                    // 切到 Apple：撤销任何本地模型启用态，让两套状态保持一致。
                    if let enabledID = modelManager.enabledModelID {
                        modelManager.disable(enabledID)
                    }
                case .local(let id):
                    do { try modelManager.enable(id) }
                    catch { modelManager.notice = "启用失败：\(error.localizedDescription)" }
                }
            }
        )
    }

    var body: some View {
        List {
            Section {
                navRow(icon: "lock.shield", tint: Theme.accent, title: "数据权限", value: nil) {
                    PermissionsView()
                }
                navRow(icon: "cpu", tint: Theme.accent, title: "本地模型", value: nil) {
                    ModelCatalogView()
                }
            } header: { SectionHeader(title: "通用") }

            Section {
                engineCard
            } header: { SectionHeader(title: "推理引擎") }

            Section {
                thinkingCard
            } header: { SectionHeader(title: "思考模式") }

            Section {
                appearanceCard
            } header: { SectionHeader(title: "外观") }

            Section {
                navRow(icon: "icloud.and.arrow.down", tint: Theme.accent,
                       title: "已下载模型", value: "\(modelManager.downloaded.count)") {
                    DownloadedModelsView()
                }
            } header: { SectionHeader(title: "本地数据") }

            Section {
                infoRow(icon: "info.circle", tint: Theme.textSecondary, title: "版本", value: "1.0")
                navRow(icon: "lock.shield", tint: Theme.accent,
                       title: "隐私说明", value: "数据本地处理") {
                    privacyView
                }
            } header: { SectionHeader(title: "关于") }

            Section {
                Text("iPhoneAgent · 完全在设备本地运行的智能体")
                    .font(Theme.fontFootnote)
                    .foregroundStyle(Theme.textTertiary)
                    .frame(maxWidth: .infinity, alignment: .center)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle("设置")
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: - 行

    private let inset = EdgeInsets(top: 7, leading: 20, bottom: 7, trailing: 20)

    private func navRow<Content: View>(
        icon: String, tint: Color, title: String, value: String?,
        @ViewBuilder destination: () -> Content
    ) -> some View {
        // 关键修复：去掉手动加的 chevron——NavigationLink 默认就有一个右侧箭头，
        // 加上去会显示两个，视觉重复且不专业。只需在 label 里展示 icon / title / value。
        NavigationLink(destination: destination) {
            HStack(spacing: 12) {
                IconTile(systemName: icon, tint: tint)
                Text(title).font(Theme.fontHeadline).foregroundStyle(Theme.textPrimary)
                Spacer()
                if let value {
                    Text(value)
                        .font(Theme.fontCaption)
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            .padding(14)
            .surfaceCard(radius: Theme.radiusRow, elevation: .card)
        }
        .buttonStyle(.plain)
        .listRowSeparator(.hidden)
        .listRowInsets(inset)
    }

    private func infoRow(icon: String, tint: Color, title: String, value: String) -> some View {
        HStack(spacing: 12) {
            IconTile(systemName: icon, tint: tint)
            Text(title).font(Theme.fontHeadline).foregroundStyle(Theme.textPrimary)
            Spacer()
            Text(value)
                .font(Theme.fontCaption)
                .foregroundStyle(Theme.textSecondary)
        }
        .padding(14)
        .surfaceCard(radius: Theme.radiusRow, elevation: .card)
        .listRowSeparator(.hidden)
        .listRowInsets(inset)
    }

    // MARK: - 推理引擎卡

    private var engineCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                IconTile(systemName: "cpu", tint: Theme.accent)
                Text("推理引擎").font(Theme.fontHeadline).foregroundStyle(Theme.textPrimary)
                Spacer()
                statusBadge
            }

            Picker("推理引擎", selection: activeBinding) {
                if EngineSettings.shared.appleAvailable {
                    Text("Apple 端侧模型（设备内置）").tag(ActiveEngine.apple)
                }
                ForEach(modelManager.downloaded) { dm in
                    Text("\(dm.directoryName)（\(Self.sizeString(dm.sizeBytes))）")
                        .tag(ActiveEngine.local(modelID: dm.id))
                }
            }
            .pickerStyle(.menu)
            .tint(Theme.accent)

            if let reason = engineStatus.reason {
                Text(reason)
                    .font(Theme.fontCaption2)
                    .foregroundStyle(Theme.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !isMLXLinked {
                Text(mlxUnavailableHint)
                    .font(Theme.fontCaption2)
                    .foregroundStyle(Theme.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !EngineSettings.shared.appleAvailable {
                Text("Apple 端侧模型需 iOS 26+ 并开启 Apple Intelligence。")
                    .font(Theme.fontCaption2)
                    .foregroundStyle(Theme.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14)
        .surfaceCard(radius: Theme.radiusRow, elevation: .card)
        .listRowSeparator(.hidden)
        .listRowInsets(inset)
    }

    // MARK: - 思考模式卡

    private var thinkingCard: some View {
        HStack(spacing: 10) {
            IconTile(systemName: "brain.head.profile", tint: Theme.accent2)
            VStack(alignment: .leading, spacing: 3) {
                Text("思考模式")
                    .font(Theme.fontHeadline)
                    .foregroundStyle(Theme.textPrimary)
                Text("关闭时推理更快更省显存；开启时模型可深入思考更准确。无论开关如何，输出均不显示思考过程，直接呈现结果。")
                    .font(Theme.fontCaption2)
                    .foregroundStyle(Theme.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Toggle("", isOn: $thinkingEnabled)
                .labelsHidden()
                .tint(Theme.accent)
        }
        .padding(14)
        .surfaceCard(radius: Theme.radiusRow, elevation: .card)
        .listRowSeparator(.hidden)
        .listRowInsets(inset)
    }

    private var statusBadge: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(engineStatus.isOperational ? Theme.success : Theme.warning)
                .frame(width: 6, height: 6)
            Text(engineStatus.isOperational ? "可用" : "不可用")
                .font(Theme.fontCaption)
                .foregroundStyle(engineStatus.isOperational ? Theme.success : Theme.warning)
        }
    }

    /// MLX 不可用时的设置页提示文案（区分模拟器与未集成）。
    private var mlxUnavailableHint: String {
        #if targetEnvironment(simulator)
        return "iOS 模拟器不支持 MLX 推理（Metal GPU 限制）。请连接 iPhone 真机使用本地模型。"
        #else
        return "当前构建未集成 MLX 推理内核：选择本地模型需在 Xcode 添加 mlx-swift-lm 与 huggingface/swift-transformers。"
        #endif
    }

    // MARK: - 外观卡

    private var appearanceCard: some View {
        HStack(spacing: 10) {
            IconTile(systemName: "paintbrush", tint: Theme.accent2)
            Text("外观").font(Theme.fontHeadline).foregroundStyle(Theme.textPrimary)
            Spacer()
            Picker("外观", selection: $appearanceRaw) {
                ForEach(AppearanceMode.allCases) { mode in
                    Text(mode.displayName).tag(mode.rawValue)
                }
            }
            .pickerStyle(.segmented)
            .fixedSize()
        }
        .padding(14)
        .surfaceCard(radius: Theme.radiusRow, elevation: .card)
        .listRowSeparator(.hidden)
        .listRowInsets(inset)
    }

    private var privacyView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("隐私说明").font(Theme.fontTitle).foregroundStyle(Theme.textPrimary)
                Text("iPhoneAgent 所有推理与数据分析均在你的设备本地完成。我们不会上传你的健康、照片、位置等任何隐私数据。你可以在「数据权限」中随时撤销授权。")
                    .font(Theme.fontBody)
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(Theme.spacing)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Theme.background)
        .navigationTitle("隐私说明")
        .navigationBarTitleDisplayMode(.inline)
    }

    private static func sizeString(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}

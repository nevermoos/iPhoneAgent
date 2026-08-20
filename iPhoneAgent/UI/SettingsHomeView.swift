// iPhoneAgent · UI Layer
// 设置 Tab（设计稿 06）：居中大标题「设置」+ 三组白卡（权限 / 模型 / 关于）。
// 视觉规范：每行左侧紫渐变小图标（10% 透明底 + 紫色 SF Symbol），标题 + 副标题，
// 右侧或 Toggle 或右箭头。整体走 iPhoneAgent 浅色 Theme。
//
// 所有入口均为真实可用的功能：
// - 权限组：相册 / 健康 / 位置 / 通知，Toggle 打开即真实发起系统授权，状态实时反映。
// - 模型组：模型下载（ModelCatalogView）、模型管理（DownloadedModelsView）、推理引擎（仅显示当前）。
// - 关于：版本（唯一，从 Bundle 读取）、使用指南、隐私说明。

import SwiftUI
import UserNotifications
import HealthKit

struct SettingsHomeView: View {
    @AppStorage("appearance") private var appearanceRaw = AppearanceMode.system.rawValue

    @State private var photoAuth: AuthState = .unknown
    @State private var healthAuth: AuthState = .unknown
    @State private var locationAuth: AuthState = .unknown
    @State private var notificationAuth: AuthState = .unknown
    @State private var contactsAuth: AuthState = .unknown

    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase

    /// 统一使用 AppEnvironment 装配的模型管理器（与下载页 / 聊天页同一实例），
    /// 避免 ModelManager.shared 与 AppEnvironment.shared.modelManager 两份状态不同步导致「空数据」。
    private var modelManager: ModelManager { AppEnvironment.shared.modelManager }
    private var engineStatus: EngineStatus { AppEnvironment.shared.effectiveEngineStatus }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // 顶部「设置」标题固定，不随列表滚动。
                header
                    .padding(.top, 4)
                    .padding(.bottom, 12)

                ScrollView {
                    VStack(alignment: .leading, spacing: 22) {
                        permissionSection
                        modelSection
                        aboutSection

                        Text("iPhoneAgent · 端侧 AI 助手")
                            .font(Theme.fontFootnote)
                            .foregroundStyle(Theme.textTertiary)
                            .frame(maxWidth: .infinity, alignment: .center)
                            .padding(.top, 4)
                    }
                    .padding(.horizontal, Theme.spacing)
                    .padding(.bottom, 30)
                }
            }
            .background(Theme.background.ignoresSafeArea())
            .navigationBarHidden(true)
            // 一级页面显式显示底部 Tab 栏，返回时与页面同步出现。
            .toolbar(.visible, for: .tabBar)
        }
        .task { await refreshAuth() }
        // 用户从系统设置返回（scenePhase 回到 active）时，及时刷新各权限开关状态。
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active {
                Task { await refreshAuth() }
            }
        }
    }

    // MARK: - 头部

    private var header: some View {
        HStack {
            Text("设置")
                .font(Theme.fontLargeTitle)
                .foregroundStyle(Theme.textPrimary)
            Spacer()
        }
        .padding(.horizontal, Theme.spacing)
    }

    // MARK: - 权限组

    private var permissionSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("权限")
            VStack(spacing: 0) {
                permissionRow(icon: "photo.fill", tint: Theme.photoBlue,
                              title: "相册访问", subtitle: "用于人脸归并与场景识别",
                              auth: photoAuth) { await requestPhotos() }
                divider
                permissionRow(icon: "heart.fill", tint: Theme.danger,
                              title: "健康数据", subtitle: "读取步数、心率、睡眠等健康指标",
                              auth: healthAuth) { await requestHealth() }
                divider
                permissionRow(icon: "location.fill", tint: Theme.statusGreen,
                              title: "位置数据", subtitle: "常去地点与地理语义分析",
                              auth: locationAuth) { await requestLocation() }
                divider
                permissionRow(icon: "bell.fill", tint: Theme.warning,
                              title: "通知", subtitle: "后台整理完成提醒",
                              auth: notificationAuth) { await requestNotifications() }
                divider
                permissionRow(icon: "person.crop.rectangle.stack", tint: Theme.accent,
                              title: "通讯录", subtitle: "导入系统联系人并批量建档",
                              auth: contactsAuth) { await requestContacts() }
            }
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(Theme.hairline, lineWidth: 0.8)
            )
        }
    }

    // MARK: - 模型组

    private var modelSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("模型")
            VStack(spacing: 0) {
                navRow(icon: "square.and.arrow.down.fill", tint: Theme.accent,
                       title: "模型下载", subtitle: "获取更多本地推理模型", value: nil) {
                    ModelCatalogView()
                }
                divider
                navRow(icon: "folder.fill", tint: Theme.accent,
                       title: "模型管理", subtitle: "查看、启用、删除已下载模型",
                       value: "\(modelManager.downloaded.count) 个") {
                    DownloadedModelsView()
                }
                divider
                engineRow
            }
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(Theme.hairline, lineWidth: 0.8)
            )
        }
    }

    /// 推理引擎信息行：仅显示当前正在使用的引擎与状态（选择入口在「模型管理」里通过开关切换）。
    private var engineRow: some View {
        HStack(spacing: 12) {
            IconTile(systemName: "cpu.fill", tint: Theme.accent, size: 36, iconSize: 18, radius: 10)
            VStack(alignment: .leading, spacing: 3) {
                Text("推理引擎")
                    .font(Theme.fontHeadline)
                    .foregroundStyle(Theme.textPrimary)
                Text(engineStatus.displayName)
                    .font(Theme.fontCaption)
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            statusBadge
        }
        .padding(14)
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

    // MARK: - 关于组

    private var aboutSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("关于")
            VStack(spacing: 0) {
                infoRow(icon: "info.circle.fill", tint: Theme.textSecondary,
                        title: "版本", value: appVersion)
                divider
                navRow(icon: "questionmark.circle.fill", tint: Theme.textSecondary,
                       title: "使用指南", subtitle: nil, value: nil) {
                    UserGuideView()
                }
                divider
                navRow(icon: "lock.shield.fill", tint: Theme.textSecondary,
                       title: "隐私说明", subtitle: nil, value: nil) {
                    PrivacyDetailView()
                }
            }
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(Theme.hairline, lineWidth: 0.8)
            )
        }
    }

    // MARK: - 复用组件

    private func sectionTitle(_ text: String) -> some View {
        Text(text)
            .font(Theme.fontSection)
            .foregroundStyle(Theme.textTertiary)
            .textCase(nil)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 4)
    }

    /// 权限行：Toggle 打开时真实申请权限，关闭时引导到系统设置撤销。
    private func permissionRow(icon: String,
                               tint: Color,
                               title: String,
                               subtitle: String,
                               auth: AuthState,
                               request: @escaping () async -> Void) -> some View {
        HStack(spacing: 12) {
            IconTile(systemName: icon, tint: tint, size: 36, iconSize: 18, radius: 10)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(Theme.fontHeadline)
                    .foregroundStyle(Theme.textPrimary)
                Text(subtitle)
                    .font(Theme.fontCaption)
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            if auth == .unknown {
                ProgressView()
                    .scaleEffect(0.8)
                    .tint(Theme.accent)
            } else if auth == .unsupported {
                Text("不支持")
                    .font(Theme.fontCaption)
                    .foregroundStyle(Theme.textTertiary)
            } else {
                Toggle("", isOn: Binding(
                    get: { auth == .granted },
                    set: { on in
                        if on {
                            if auth == .denied {
                                // 已被系统拒绝：app 内无法再次弹框，引导到系统设置。
                                openSystemSettings()
                            } else {
                                // 首次申请（notDetermined）：弹系统授权框。
                                Task { await request() }
                            }
                        } else {
                            // 关闭：引导到系统设置撤销。
                            openSystemSettings()
                        }
                    }
                ))
                .labelsHidden()
                .tint(Theme.accent)
            }
        }
        .padding(14)
    }

    private func navRow<Destination: View>(icon: String,
                                           tint: Color,
                                           title: String,
                                           subtitle: String?,
                                           value: String?,
                                           @ViewBuilder destination: @escaping () -> Destination) -> some View {
        NavigationLink {
            destination()
                .toolbar(.hidden, for: .tabBar)
        } label: {
            HStack(spacing: 12) {
                IconTile(systemName: icon, tint: tint, size: 36, iconSize: 18, radius: 10)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(Theme.fontHeadline)
                        .foregroundStyle(Theme.textPrimary)
                    if let subtitle {
                        Text(subtitle)
                            .font(Theme.fontCaption)
                            .foregroundStyle(Theme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 0)
                if let value {
                    Text(value)
                        .font(Theme.fontCaption)
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            .padding(14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func infoRow(icon: String, tint: Color, title: String, value: String) -> some View {
        HStack(spacing: 12) {
            IconTile(systemName: icon, tint: tint, size: 36, iconSize: 18, radius: 10)
            Text(title)
                .font(Theme.fontHeadline)
                .foregroundStyle(Theme.textPrimary)
            Spacer(minLength: 0)
            Text(value)
                .font(Theme.fontCaption)
                .foregroundStyle(Theme.textSecondary)
        }
        .padding(14)
    }

    private var divider: some View {
        Rectangle()
            .fill(Theme.hairline)
            .frame(height: 0.8)
            .padding(.leading, 62)
    }

    // MARK: - 数据

    private var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
    }

    // MARK: - 权限

    private enum AuthState: Equatable {
        case unknown, notDetermined, granted, denied, unsupported
    }

    private func refreshAuth() async {
        let p = await Permissions.status(.photoLibrary)
        let h = await Permissions.status(.health)
        let l = await Permissions.status(.location)
        let c = await Permissions.status(.contacts)
        let notif = await UNUserNotificationCenter.current().notificationSettings()
        await MainActor.run {
            photoAuth = Self.mapAuth(p)
            locationAuth = Self.mapAuth(l)
            contactsAuth = Self.mapAuth(c)
            // 健康数据在设备不可用时（如模拟器）明确标记为「不支持」，
            // 而不是显示成永远点不动的开关。
            healthAuth = HKHealthStore.isHealthDataAvailable() ? Self.mapAuth(h) : .unsupported
            notificationAuth = Self.mapNotificationAuth(notif.authorizationStatus)
        }
    }

    /// 将全局 `AuthorizationStatus` 映射为 UI 状态（区分「未决定」与「已拒绝」）。
    private static func mapAuth(_ s: AuthorizationStatus) -> AuthState {
        switch s {
        case .authorized, .limited: return .granted
        case .denied, .restricted: return .denied
        case .notDetermined: return .notDetermined
        }
    }

    private static func mapNotificationAuth(_ s: UNAuthorizationStatus) -> AuthState {
        switch s {
        case .authorized, .provisional, .ephemeral: return .granted
        case .denied: return .denied
        case .notDetermined: return .notDetermined
        @unknown default: return .notDetermined
        }
    }

    // 授权请求成功后**立即**把状态置为 granted，让 Toggle 即时打开，
    // 不再依赖 refreshAuth 的二次异步读取（避免“授予了权限但开关没反应”）。

    private func requestPhotos() async {
        do {
            try await Permissions.request(.photoLibrary)
            photoAuth = .granted
        } catch {
            photoAuth = .denied
        }
        await refreshAuth()
    }

    private func requestHealth() async {
        guard HKHealthStore.isHealthDataAvailable() else {
            healthAuth = .unsupported
            return
        }
        do {
            try await Permissions.request(.health)
            healthAuth = .granted
        } catch {
            healthAuth = .denied
        }
        await refreshAuth()
    }

    private func requestLocation() async {
        do {
            try await Permissions.request(.location)
            locationAuth = .granted
        } catch {
            locationAuth = .denied
        }
        await refreshAuth()
    }

    private func requestContacts() async {
        do {
            try await Permissions.request(.contacts)
            contactsAuth = .granted
        } catch {
            contactsAuth = .denied
        }
        await refreshAuth()
    }

    private func requestNotifications() async {
        do {
            let granted = try await UNUserNotificationCenter.current()
                .requestAuthorization(options: [.alert, .sound, .badge])
            notificationAuth = granted ? .granted : .denied
        } catch {
            notificationAuth = .denied
        }
        await refreshAuth()
    }

    private func openSystemSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        openURL(url)
    }
}

// MARK: - 隐私说明页

private struct PrivacyDetailView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("隐私说明")
                    .font(Theme.fontTitle)
                    .foregroundStyle(Theme.textPrimary)
                Group {
                    Text("数据加密")
                        .font(Theme.fontHeadline)
                        .foregroundStyle(Theme.textPrimary)
                    Text("iPhoneAgent 的所有数据都在本机存储，并使用 iOS 系统级 Keychain 进行加密。")
                        .font(Theme.fontBody)
                        .foregroundStyle(Theme.textSecondary)
                    Text("本地处理")
                        .font(Theme.fontHeadline)
                        .foregroundStyle(Theme.textPrimary)
                    Text("我们不会向云端发送任何照片、健康或位置数据；所有的分析与推理都在设备本地完成。")
                        .font(Theme.fontBody)
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            .padding(Theme.spacing)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle("隐私说明")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - 使用指南页

private struct UserGuideView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("使用指南")
                    .font(Theme.fontTitle)
                    .foregroundStyle(Theme.textPrimary)
                guideItem(icon: "bubble.left.and.bubble.right.fill",
                          title: "聊天",
                          body: "与端侧 AI 助手对话，可分析健康、照片与位置。点击右上角铅笔新建对话，长按对话可重命名或删除。")
                guideItem(icon: "photo.on.rectangle.angled",
                          title: "照片",
                          body: "按人物 / 场景 / 重复自动整理。点击进度卡中的「开始整理」即可在后台分析相册。")
                guideItem(icon: "person.2.fill",
                          title: "人脉",
                          body: "从相册、微信截图、通讯录或手动录入联系人，并查看关系图谱。")
                guideItem(icon: "gearshape.fill",
                          title: "设置",
                          body: "管理数据权限、下载本地模型，并在「模型管理」中切换当前推理引擎。")
            }
            .padding(Theme.spacing)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle("使用指南")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func guideItem(icon: String, title: String, body: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                Text(title)
                    .font(Theme.fontHeadline)
                    .foregroundStyle(Theme.textPrimary)
            }
            Text(body)
                .font(Theme.fontBody)
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

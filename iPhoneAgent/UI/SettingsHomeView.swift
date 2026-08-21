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
import EventKit

struct SettingsHomeView: View {
    @AppStorage("appearance") private var appearanceRaw = AppearanceMode.system.rawValue

    @State private var photoAuth: AuthState = .unknown
    @State private var healthAuth: AuthState = .unknown
    @State private var locationAuth: AuthState = .unknown
    @State private var notificationAuth: AuthState = .unknown
    @State private var contactsAuth: AuthState = .unknown
    @State private var calendarAuth: AuthState = .unknown
    @State private var remindersAuth: AuthState = .unknown
    @State private var notesAuth: AuthState = .denied  // 备忘录无法查询真实状态，固定显示「去设置」

    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase

    /// 统一使用 AppEnvironment 装配的模型管理器（与下载页 / 聊天页同一实例），
    /// 避免 ModelManager.shared 与 AppEnvironment.shared.modelManager 两份状态不同步导致「空数据」。
    private var modelManager: ModelManager { AppEnvironment.shared.modelManager }
    private var engineStatus: EngineStatus { AppEnvironment.shared.effectiveEngineStatus }

    /// 设置 Tab 内部导航路径：空 = 一级页面（显示 Tab 栏），非空 = 进入二级页面（隐藏 Tab 栏）。
    @State private var settingsPath = NavigationPath()

    /// 设置页二级入口（模型下载 / 模型管理 / 使用指南 / 隐私说明）。
    private enum SettingsRoute: Hashable {
        case modelCatalog, downloadedModels, userGuide, privacy
    }

    var body: some View {
        NavigationStack(path: $settingsPath) {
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
            .navigationDestination(for: SettingsRoute.self) { route in
                switch route {
                case .modelCatalog:     ModelCatalogView()
                case .downloadedModels: DownloadedModelsView()
                case .userGuide:        UserGuideView()
                case .privacy:          PrivacyDetailView()
                }
            }
        }
        // 一级页面（path 为空）显示 Tab 栏；进入二级页面（path 非空）自动隐藏，返回时恢复。
        .toolbar(settingsPath.isEmpty ? .visible : .hidden, for: .tabBar)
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
                              auth: healthAuth,
                              settingsURL: URL(string: "x-apple-health://")) { await requestHealth() }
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
                divider
                permissionRow(icon: "calendar", tint: Theme.danger,
                              title: "日历", subtitle: "读取日程安排，分析时间规律",
                              auth: calendarAuth) { await requestCalendar() }
                divider
                permissionRow(icon: "checklist", tint: Theme.warning,
                              title: "提醒事项", subtitle: "读取待办，分析任务完成度",
                              auth: remindersAuth) { await requestReminders() }
                divider
                permissionRow(icon: "note.text", tint: Theme.photoBlue,
                              title: "备忘录", subtitle: "读取笔记内容，辅助记忆检索",
                              auth: notesAuth,
                              settingsURL: nil) { await requestNotes() }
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
                       title: "模型下载", subtitle: "获取更多本地推理模型", value: nil,
                       route: .modelCatalog)
                divider
                navRow(icon: "folder.fill", tint: Theme.accent,
                       title: "模型管理", subtitle: "查看、启用、删除已下载模型",
                       value: "\(modelManager.downloaded.count) 个",
                       route: .downloadedModels)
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
                       title: "使用指南", subtitle: nil, value: nil,
                       route: .userGuide)
                divider
                navRow(icon: "lock.shield.fill", tint: Theme.textSecondary,
                       title: "隐私说明", subtitle: nil, value: nil,
                       route: .privacy)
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

    /// 权限行：
    /// - 未决定（notDetermined）：点击 Toggle 弹系统授权框；
    /// - 已授权（granted / limited）：显示「已授权」标签按钮，点击跳转到对应系统授权详情页
    ///   （健康 → 健康 App 的数据授权页；其他 → 系统 App 设置页）；
    /// - 已拒绝（denied / restricted）：显示「去设置」按钮，点击跳转系统设置。
    private func permissionRow(icon: String,
                               tint: Color,
                               title: String,
                               subtitle: String,
                               auth: AuthState,
                               settingsURL: URL? = nil,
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
            authControl(auth: auth, settingsURL: settingsURL, request: request)
        }
        .padding(14)
    }

    @ViewBuilder
    private func authControl(auth: AuthState,
                             settingsURL: URL?,
                             request: @escaping () async -> Void) -> some View {
        switch auth {
        case .unknown:
            ProgressView()
                .scaleEffect(0.8)
                .tint(Theme.accent)
        case .unsupported:
            Text("不支持")
                .font(Theme.fontCaption)
                .foregroundStyle(Theme.textTertiary)
        case .notDetermined:
            // 未授权：显示「去授权」胶囊按钮，点击触发系统授权框。
            authBadge(text: "去授权", dotColor: Theme.accent, textColor: Theme.accent,
                      bgColor: Theme.accent.opacity(0.10)) {
                Task { await request() }
            }
        case .granted:
            // 已授权：显示「已授权」绿色胶囊按钮，点击跳转对应授权详情页。
            authBadge(text: "已授权", dotColor: Theme.success, textColor: Theme.success,
                      bgColor: Theme.successTint) {
                if let url = settingsURL ?? URL(string: UIApplication.openSettingsURLString) {
                    openURL(url)
                }
            }
        case .denied:
            // 已拒绝：显示「去设置」橙色胶囊按钮，点击跳转系统设置。
            authBadge(text: "去设置", dotColor: Theme.warning, textColor: Theme.warning,
                      bgColor: Color(hex: 0xF59E0B).opacity(0.12)) {
                if let url = settingsURL ?? URL(string: UIApplication.openSettingsURLString) {
                    openURL(url)
                }
            }
        }
    }

    /// 统一的胶囊状权限状态按钮。
    private func authBadge(text: String,
                           dotColor: Color,
                           textColor: Color,
                           bgColor: Color,
                           action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Circle()
                    .fill(dotColor)
                    .frame(width: 6, height: 6)
                Text(text)
                    .font(Theme.fontCaption)
                    .foregroundStyle(textColor)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(bgColor, in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private func navRow(icon: String,
                        tint: Color,
                        title: String,
                        subtitle: String?,
                        value: String?,
                        route: SettingsRoute) -> some View {
        NavigationLink(value: route) {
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
        let eventStatus = EKEventStore.authorizationStatus(for: .event)
        let reminderStatus = EKEventStore.authorizationStatus(for: .reminder)
        await MainActor.run {
            photoAuth = Self.mapAuth(p)
            locationAuth = Self.mapAuth(l)
            contactsAuth = Self.mapAuth(c)
            // 健康数据在设备不可用时（如模拟器）明确标记为「不支持」。
            healthAuth = HKHealthStore.isHealthDataAvailable() ? Self.mapAuth(h) : .unsupported
            notificationAuth = Self.mapNotificationAuth(notif.authorizationStatus)
            calendarAuth = Self.mapEventAuth(eventStatus)
            remindersAuth = Self.mapEventAuth(reminderStatus)
            // 备忘录无 App 内状态查询/请求 API（iOS 17+ 沙盒式访问），固定显示「去设置」。
            notesAuth = .denied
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

    /// EventKit（日历 / 提醒事项）授权状态映射（iOS 17+ 统一为 EKAuthorizationStatus）。
    private static func mapEventAuth(_ s: EKAuthorizationStatus) -> AuthState {
        switch s {
        case .authorized, .fullAccess, .writeOnly: return .granted
        case .denied, .restricted: return .denied
        case .notDetermined: return .notDetermined
        @unknown default: return .notDetermined
        }
    }

    // 授权请求后通过 refreshAuth() 拉取真实系统状态，避免乐观赋值导致「显示已授权但其实没勾选」。

    private func requestPhotos() async {
        do { try await Permissions.request(.photoLibrary) } catch {}
        await refreshAuth()
    }

    private func requestHealth() async {
        guard HKHealthStore.isHealthDataAvailable() else {
            healthAuth = .unsupported
            return
        }
        do { try await Permissions.request(.health) } catch {}
        await refreshAuth()
    }

    private func requestLocation() async {
        do { try await Permissions.request(.location) } catch {}
        await refreshAuth()
    }

    private func requestContacts() async {
        do { try await Permissions.request(.contacts) } catch {}
        await refreshAuth()
    }

    private func requestNotifications() async {
        do { _ = try await UNUserNotificationCenter.current()
                .requestAuthorization(options: [.alert, .sound, .badge]) } catch {}
        await refreshAuth()
    }

    private func requestCalendar() async {
        let store = EKEventStore()
        let granted: Bool
        if #available(iOS 17.0, *) {
            granted = (try? await store.requestFullAccessToEvents()) ?? false
        } else {
            granted = (try? await withCheckedThrowingContinuation { (cont: CheckedContinuation<Bool, Error>) in
                store.requestAccess(to: .event) { ok, err in
                    if let err { cont.resume(throwing: err) } else { cont.resume(returning: ok) }
                }
            }) ?? false
        }
        calendarAuth = granted ? .granted : .denied
        await refreshAuth()
    }

    private func requestReminders() async {
        let store = EKEventStore()
        let granted: Bool
        if #available(iOS 17.0, *) {
            granted = (try? await store.requestFullAccessToReminders()) ?? false
        } else {
            granted = (try? await withCheckedThrowingContinuation { (cont: CheckedContinuation<Bool, Error>) in
                store.requestAccess(to: .reminder) { ok, err in
                    if let err { cont.resume(throwing: err) } else { cont.resume(returning: ok) }
                }
            }) ?? false
        }
        remindersAuth = granted ? .granted : .denied
        await refreshAuth()
    }

    private func requestNotes() async {
        // 备忘录无 App 内请求 API（iOS 17+ 沙盒式访问），引导用户到系统设置中开启。
        openSystemSettings()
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
            VStack(alignment: .leading, spacing: 18) {
                Text("隐私说明")
                    .font(Theme.fontTitle)
                    .foregroundStyle(Theme.textPrimary)

                privacyCard(
                    icon: "lock.shield.fill",
                    tint: Theme.accent,
                    title: "数据加密与存储",
                    body: "iPhoneAgent 的所有本地数据（对话记录、人脉档案、照片分析结果）均存储于本机应用沙盒，并使用 iOS 系统级 Keychain 加密敏感凭证。我们不内置任何云端账户体系，也无法在你的设备之外访问这些数据。"
                )

                privacyCard(
                    icon: "cpu.fill",
                    tint: Theme.accent2,
                    title: "端侧推理（不上云）",
                    body: "所有 AI 推理都在你的 iPhone 本地完成：Apple 端侧模型使用设备内置的神经网络引擎；MLX 本地模型权重下载后仅存于本机沙盒，推理过程不发起任何网络请求。你的健康、照片、位置等敏感数据绝不会被上传到任何服务器。"
                )

                privacyCard(
                    icon: "hand.raised.fill",
                    tint: Theme.danger,
                    title: "按需授权 · 可随时撤销",
                    body: "健康、照片、位置、通讯录等均为系统级授权，App 仅在你主动开启对应权限后才会读取相关数据，且仅用于你发起的对话分析。你可在「设置 → 数据权限」或系统「设置 → 隐私与安全性」中随时撤销授权，撤销后对应功能将自动降级并停止读取。"
                )

                privacyCard(
                    icon: "externaldrive.fill",
                    tint: Theme.photoBlue,
                    title: "模型权重的本地存储",
                    body: "下载的本地推理模型权重（如 Gemma / Qwen）仅保存在本机应用沙盒目录，删除 App 或在「模型管理」中删除模型后即彻底移除。我们不会在卸载后保留任何残留数据。"
                )

                privacyCard(
                    icon: "person.crop.circle.badge.checkmark",
                    tint: Theme.success,
                    title: "无追踪 · 无广告",
                    body: "iPhoneAgent 不包含任何第三方广告 SDK、用户行为追踪或分析统计代码，不收集设备标识符，不进行跨 App 跟踪。App 内所有功能完全离线可用（模型下载环节除外，仅向模型托管方发起下载请求）。"
                )

                Text("如你对隐私有任何疑问，可在 App 内「设置 → 关于」中查看版本信息。")
                    .font(Theme.fontCaption)
                    .foregroundStyle(Theme.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
            .frame(maxWidth: 680, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle("隐私说明")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
    }

    private func privacyCard(icon: String, tint: Color, title: String, body: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                IconTile(systemName: icon, tint: tint, size: 36, iconSize: 18, radius: 10)
                Text(title)
                    .font(Theme.fontHeadline)
                    .foregroundStyle(Theme.textPrimary)
            }
            Text(body)
                .font(Theme.fontBody)
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .surfaceCard(radius: 16, elevation: .card)
    }
}

// MARK: - 使用指南页

private struct UserGuideView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("使用指南")
                    .font(Theme.fontTitle)
                    .foregroundStyle(Theme.textPrimary)

                Text("iPhoneAgent 是一个完全运行在你 iPhone 本地的 AI 助手。它能分析你手机里的健康、照片、位置等数据，也能回答常规对话问题——所有推理都在设备本地完成，不上传任何隐私数据。")
                    .font(Theme.fontBody)
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)

                guideItem(icon: "bubble.left.and.bubble.right.fill",
                          tint: Theme.accent,
                          title: "聊天",
                          points: [
                            "与端侧 AI 助手对话，可直接询问健康、照片、位置等本地数据分析问题。",
                            "点击右上角铅笔新建对话，长按对话可重命名或删除。",
                            "首次使用需在「设置 → 模型」下载并启用一个本地模型，或使用 Apple 端侧模型（iOS 26+）。",
                            "对话中的「正在读取健康数据…」等状态提示表明 AI 正在调用本地工具拉取真实数据后再生成结论。"
                          ])

                guideItem(icon: "photo.on.rectangle.angled",
                          tint: Theme.photoBlue,
                          title: "照片",
                          points: [
                            "按人物 / 场景 / 重复自动整理相册。",
                            "点击照片页右上角「✨」进入分析页，开始扫描相册并识别人脸与场景。",
                            "分析支持暂停 / 继续 / 重新整理，退出分析页会自动暂停以节省电量。",
                            "分析完成后，人物聚类结果与场景标签将出现在对应分页中。"
                          ])

                guideItem(icon: "person.2.fill",
                          tint: Theme.accent2,
                          title: "人脉",
                          points: [
                            "从相册人脸聚类、通讯录、微信截图或手动录入联系人。",
                            "点击单个联系人查看详情，包含合影统计、关系标签与最近合影。",
                            "支持为联系人添加关系标签、地区、身份等元信息，便于 AI 分析。",
                            "「关系图谱」可可视化展示人脉之间的关联。"
                          ])

                guideItem(icon: "gearshape.fill",
                          tint: Theme.warning,
                          title: "设置",
                          points: [
                            "「数据权限」：管理健康、照片、位置、通讯录、日历、提醒事项、备忘录等系统授权，点击已授权项可跳转到对应系统授权详情页。",
                            "「模型下载」：从模型目录下载本地推理模型（Gemma / Qwen 等 MLX 模型）。",
                            "「模型管理」：查看、启用、删除已下载模型，切换当前推理引擎。",
                            "「思考模式」：关闭时推理更快更省显存，开启时模型可深入思考更准确。",
                            "「外观」：跟随系统 / 浅色 / 深色。"
                          ])

                Text("提示：模拟器无摄像头与健康数据，相关功能请在真机上体验。")
                    .font(Theme.fontCaption)
                    .foregroundStyle(Theme.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
            .frame(maxWidth: 680, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle("使用指南")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
    }

    private func guideItem(icon: String, tint: Color, title: String, points: [String]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                IconTile(systemName: icon, tint: tint, size: 36, iconSize: 18, radius: 10)
                Text(title)
                    .font(Theme.fontHeadline)
                    .foregroundStyle(Theme.textPrimary)
            }
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(points.enumerated()), id: \.offset) { _, point in
                    HStack(alignment: .top, spacing: 8) {
                        Circle()
                            .fill(tint)
                            .frame(width: 4, height: 4)
                            .padding(.top, 8)
                        Text(point)
                            .font(Theme.fontBody)
                            .foregroundStyle(Theme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .surfaceCard(radius: 16, elevation: .card)
    }
}

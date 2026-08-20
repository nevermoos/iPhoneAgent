// iPhoneAgent · UI Layer
// 数据权限（设计稿 05）：介绍卡 + 权限行（图标底衬 + 文案 + 强调色开关）。
// 使用真实 Permissions.request / status 异步授权流程。

import SwiftUI

struct PermissionsView: View {
    @State private var statuses: [PermissionKind: AuthorizationStatus] = [:]
    @State private var busy: PermissionKind?

    var body: some View {
        List {
            Section {
                introCard
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(top: 4, leading: 20, bottom: 10, trailing: 20))
            }

            Section {
                ForEach(PermissionKind.allCases, id: \.self) { kind in
                    permissionRow(kind)
                        .listRowSeparator(.hidden)
                        .listRowInsets(EdgeInsets(top: 7, leading: 20, bottom: 7, trailing: 20))
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle("数据权限")
        .navigationBarTitleDisplayMode(.inline)
        .task { await refresh() }
    }

    private let rowInset = EdgeInsets(top: 7, leading: 20, bottom: 7, trailing: 20)

    private var introCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                IconTile(systemName: "lock.shield", tint: Theme.accent, size: 36, iconSize: 18, radius: 10)
                Text("数据权限")
                    .font(Theme.fontHeadline)
                    .foregroundStyle(Theme.textPrimary)
            }
            Text("iPhoneAgent 仅在本地读取以下授权数据，可随时在系统设置中撤销。")
                .font(Theme.fontCaption)
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Text("未授权的数据将不会被读取或用于任何分析。")
                .font(Theme.fontCaption2)
                .foregroundStyle(Theme.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .surfaceCard(radius: 14, elevation: .card)
    }

    private func permissionRow(_ kind: PermissionKind) -> some View {
        let granted = isGranted(kind)
        return HStack(spacing: 12) {
            IconTile(systemName: kind.icon, tint: kind.tint)
            VStack(alignment: .leading, spacing: 3) {
                Text(kind.title)
                    .font(Theme.fontHeadline)
                    .foregroundStyle(Theme.textPrimary)
                Text(kind.subtitle)
                    .font(Theme.fontCaption)
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            if busy == kind {
                ProgressView()
                    .scaleEffect(0.8)
                    .tint(Theme.accent)
            } else {
                Toggle(isOn: Binding(
                    get: { isGranted(kind) },
                    set: { on in if on { Task { await request(kind) } } }
                )) {}
                .tint(Theme.accent)
                .labelsHidden()
                .disabled(!granted && busy != nil)
            }
        }
        .padding(14)
        .surfaceCard(radius: Theme.radiusRow, elevation: .card)
    }

    private func isGranted(_ kind: PermissionKind) -> Bool {
        let s = statuses[kind] ?? .notDetermined
        return s == .authorized || s == .limited
    }

    private func request(_ kind: PermissionKind) async {
        busy = kind
        do { try await Permissions.request(kind) } catch { }
        await refresh()
        busy = nil
    }

    private func refresh() async {
        var s: [PermissionKind: AuthorizationStatus] = [:]
        for k in PermissionKind.allCases { s[k] = await Permissions.status(k) }
        statuses = s
    }
}

extension PermissionKind {
    var icon: String {
        switch self {
        case .health: return "heart.fill"
        case .photoLibrary: return "photo.fill"
        case .location: return "location.fill"
        case .contacts: return "person.crop.rectangle.stack"
        }
    }
    var title: String {
        switch self {
        case .health: return "健康"
        case .photoLibrary: return "照片"
        case .location: return "位置"
        case .contacts: return "通讯录"
        }
    }
    var subtitle: String {
        switch self {
        case .health: return "步数、心率、睡眠、运动"
        case .photoLibrary: return "相册检索与场景识别"
        case .location: return "常去地点与地理语义"
        case .contacts: return "系统联系人导入与批量建档"
        }
    }
    var tint: Color {
        switch self {
        case .health: return Theme.danger
        case .photoLibrary: return Theme.photoBlue
        case .location: return Theme.statusGreen
        case .contacts: return Theme.accent
        }
    }
}

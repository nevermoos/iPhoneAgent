// iPhoneAgent · UI Layer
// 本地数据权限面板：授予后本地 AI 才能读取并分析健康/照片/位置数据。

import SwiftUI

struct PermissionsView: View {
    @State private var statuses: [PermissionKind: AuthorizationStatus] = [:]
    @State private var busy: PermissionKind?

    var body: some View {
        List {
            Section {
                Text("授予权限后，本地 AI 才能读取并分析你的健康、照片与位置数据。所有分析均在设备端完成，不会上传云端。")
                    .font(Theme.fontCaption)
                    .foregroundStyle(Theme.textSecondary)
            }
            Section {
                ForEach(PermissionKind.allCases, id: \.self) { kind in
                    HStack(spacing: 12) {
                        Image(systemName: kind.icon)
                            .foregroundStyle(Theme.accent)
                            .frame(width: 22)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(kind.title)
                                .foregroundStyle(Theme.textPrimary)
                            Text(actionText(kind))
                                .font(Theme.fontCaption)
                                .foregroundStyle(Theme.textSecondary)
                        }
                        Spacer()
                        if busy == kind {
                            ProgressView()
                        } else if isGranted(kind) {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(Theme.accent)
                        } else {
                            Button(actionText(kind)) {
                                Task { await request(kind) }
                            }
                            .foregroundStyle(Theme.accent)
                        }
                    }
                    .padding(14)
                    .background(
                        Theme.surface,
                        in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
                    )
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12))
                }
            }
        }
        .listStyle(.plain)
        .navigationTitle("数据权限")
        .task { await refresh() }
    }

    private func isGranted(_ kind: PermissionKind) -> Bool {
        let s = statuses[kind] ?? .notDetermined
        return s == .authorized || s == .limited
    }

    private func actionText(_ kind: PermissionKind) -> String {
        switch statuses[kind] ?? .notDetermined {
        case .authorized, .limited: return "已授权"
        case .denied: return "去设置开启"
        case .restricted: return "受限"
        default: return "授权"
        }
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
    var title: String {
        switch self {
        case .health: return "健康（HealthKit）"
        case .photoLibrary: return "照片（PhotoKit）"
        case .location: return "位置（CoreLocation）"
        }
    }
    var icon: String {
        switch self {
        case .health: return "heart.fill"
        case .photoLibrary: return "photo.on.rectangle.angled"
        case .location: return "location.fill"
        }
    }
}

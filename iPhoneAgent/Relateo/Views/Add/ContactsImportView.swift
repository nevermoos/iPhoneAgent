import SwiftUI
import SwiftData

/// 通讯录勾选导入页。
struct ContactsImportView: View {
    @Binding var path: NavigationPath

    @Environment(RelateoEnvironment.self) private var env
    @Environment(\.modelContext) private var modelContext
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject private var viewModel = ContactsImportViewModel()

    var body: some View {
        FullScreenContainer(content: {
            Group {
                switch viewModel.state {
                case .idle, .requesting, .loading:
                    VStack(spacing: Spacing.sm) {
                        ProgressView()
                        Text("正在读取通讯录…")
                            .foregroundStyle(Color.appTextSecondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                case .denied:
                    PermissionDeniedView(kind: .contacts)
                case .ready:
                    list
                case .failed:
                    VStack(spacing: Spacing.lg) {
                        Text(viewModel.errorMessage ?? "读取失败")
                            .foregroundStyle(Color.appDanger)
                        Button("重试") {
                            Task { await viewModel.requestAndFetch(contactsService: env.contactsService) }
                        }
                        .padding(Spacing.md)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }, background: .custom(Color.appSurface))
        .immersiveToolbar()
        .navigationTitle("通讯录导入")
        .task { await viewModel.requestAndFetch(contactsService: env.contactsService) }
        .relateoErrorAlert(message: $viewModel.errorMessage)
    }

    private var list: some View {
        VStack(spacing: 0) {
            List {
                ForEach(viewModel.contacts) { contact in
                    Button {
                        withAnimation(AppMotion.for(reduce: reduceMotion, base: AppMotion.snappy)) {
                            viewModel.toggle(contact.identifier)
                            Haptics.selection()
                        }
                    } label: {
                        HStack(spacing: Spacing.sm) {
                            AvatarView(data: contact.avatarData, name: contact.fullName, size: 40)
                            VStack(alignment: .leading, spacing: Spacing.xxs) {
                                Text(contact.fullName)
                                    .foregroundStyle(Color.appTextPrimary)
                                if let phone = contact.phoneNumbers.first {
                                    Text(phone)
                                        .appStyle(.caption)
                                        .foregroundStyle(Color.appTextSecondary)
                                }
                            }
                            Spacer()
                            let selected = viewModel.selectedIDs.contains(contact.identifier)
                            Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(selected ? Color.appPrimary : Color.appTextSecondary)
                        }
                    }
                    .listRowSeparator(.hidden)
                    .swipeActions(edge: .trailing) {
                        Button(role: .destructive) {
                            withAnimation(AppMotion.for(reduce: reduceMotion, base: AppMotion.snappy)) {
                                _ = viewModel.selectedIDs.remove(contact.identifier)
                            }
                        } label: {
                            Label("取消", systemImage: "xmark")
                        }
                    }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)

            Button {
                viewModel.commit(context: modelContext)
                if viewModel.errorMessage == nil {
                    Haptics.notify(.success)
                    path = NavigationPath()
                }
            } label: {
                Text("添加选中（\(viewModel.selectedIDs.count)）")
                    .frame(maxWidth: .infinity)
                    .appPillButton()
            }
            .buttonStyle(.plain)
            .padding(.vertical, Spacing.md)
            .disabled(viewModel.selectedIDs.isEmpty)
        }
    }
}

#Preview {
    NavigationStack {
        ContactsImportView(path: .constant(NavigationPath()))
            .modelContainer(.preview)
    }
}

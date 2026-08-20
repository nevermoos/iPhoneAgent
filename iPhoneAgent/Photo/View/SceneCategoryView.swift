import SwiftUI

struct SceneCategoryView: View {
    @StateObject private var vm = SceneTagViewModel(sceneRepo: AppContainer.shared.sceneRepo)
    @State private var query = ""

    private var filtered: [SceneTagValue] {
        guard !query.isEmpty else { return vm.tags }
        return vm.tags.filter { $0.label.localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        Group {
            if vm.tags.isEmpty {
                    // 首次加载时显示加载态；用户主动分析过但确实没有标签时显示空态。
                    if vm.isLoading {
                        ProgressView("正在分类场景…").tint(PMColor.textSecondary)
                    } else {
                        EmptyStateView(
                            icon: "mountain.2.fill",
                            title: "暂无场景",
                            message: "完成一次相册分析后，系统会自动为照片打上场景标签。"
                        )
                    }
                } else {
                    ScrollView {
                        VStack(spacing: 16) {
                            PMPageHeader("场景",
                                         subtitle: "\(vm.tags.count) 个场景标签 · 点击进入相簿")

                            searchBar

                            VStack(spacing: 10) {
                                ForEach(filtered) { tag in
                                    sceneRow(tag)
                                }
                            }
                            .padding(.horizontal, 16)
                        }
                        .padding(.vertical, 8)
                    }
                }
            }
            .background(PMColor.background)
            .navigationBarHidden(true)
            .navigationDestination(for: SceneTagValue.self) { tag in
                SceneAlbumView(tag: tag)
            }
        .task { await vm.reload() }
    }

    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(PMColor.textSecondary)
            TextField("搜索场景", text: $query)
                .foregroundStyle(PMColor.textPrimary)
                .font(.pm(14))
            if !query.isEmpty {
                Button { query = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(PMColor.textSecondary)
                }
            }
        }
        .padding(12)
        .background(PMColor.surface)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(PMColor.divider, lineWidth: 1)
        )
        .padding(.horizontal, 20)
    }

    private func sceneRow(_ tag: SceneTagValue) -> some View {
        NavigationLink(value: tag) {
            HStack(spacing: 12) {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(sceneGradient(for: tag.label))
                    .frame(width: 44, height: 44)
                    .overlay(
                        Image(systemName: "photo.fill")
                            .font(.system(size: 18, weight: .medium))
                            .foregroundStyle(.white.opacity(0.85))
                    )

                VStack(alignment: .leading, spacing: 3) {
                    Text(tag.label)
                        .font(.pm(15, weight: .semibold))
                        .foregroundStyle(PMColor.textPrimary)
                    Text("\(tag.memberCount) 张")
                        .font(.pm(13, weight: .regular))
                        .foregroundStyle(PMColor.textSecondary)
                }

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(PMColor.textSecondary)
            }
            .padding(12)
            .background(PMColor.surface)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(PMColor.divider, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    private func sceneGradient(for label: String) -> LinearGradient {
        let palette: [LinearGradient] = [
            LinearGradient(colors: [Color(red: 0.30, green: 0.42, blue: 0.70), Color(red: 0.45, green: 0.35, blue: 0.65)], startPoint: .topLeading, endPoint: .bottomTrailing),
            LinearGradient(colors: [Color(red: 0.40, green: 0.55, blue: 0.45), Color(red: 0.30, green: 0.50, blue: 0.55)], startPoint: .topLeading, endPoint: .bottomTrailing),
            LinearGradient(colors: [Color(red: 0.65, green: 0.42, blue: 0.50), Color(red: 0.55, green: 0.35, blue: 0.60)], startPoint: .topLeading, endPoint: .bottomTrailing),
            LinearGradient(colors: [Color(red: 0.45, green: 0.45, blue: 0.65), Color(red: 0.35, green: 0.40, blue: 0.60)], startPoint: .topLeading, endPoint: .bottomTrailing),
            LinearGradient(colors: [Color(red: 0.55, green: 0.50, blue: 0.40), Color(red: 0.50, green: 0.40, blue: 0.45)], startPoint: .topLeading, endPoint: .bottomTrailing)
        ]
        let idx = abs(label.hashValue) % palette.count
        return palette[idx]
    }
}

import SwiftUI

struct AlbumListView: View {
    @StateObject private var manager = PhotoLibraryManager.shared

    @State private var totalCount = 0
    @State private var personCount = 0
    @State private var sceneCount = 0

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 22) {
                    PMPageHeader("相册", subtitle: totalSubtitle)

                    heroCard

                    sectionTitle("智能整理")

                    VStack(spacing: 10) {
                        smartRow(icon: "person.2.fill",
                                 tint: Color(red: 0.30, green: 0.42, blue: 0.70),
                                 title: "人物",
                                 subtitle: personCount > 0 ? "\(personCount) 位" : "端侧识别") {
                            PersonClusterView()
                        }
                        smartRow(icon: "mountain.2.fill",
                                 tint: Color(red: 0.40, green: 0.55, blue: 0.45),
                                 title: "场景",
                                 subtitle: sceneCount > 0 ? "\(sceneCount) 个标签" : "端侧分类") {
                            SceneCategoryView()
                        }
                        smartRow(icon: "rectangle.on.rectangle",
                                 tint: PMColor.accent,
                                 title: "相似 / 重复",
                                 subtitle: "清理释放空间") {
                            DuplicateCleanupView()
                        }
                    }
                    .padding(.horizontal, 16)

                    sectionTitle("我的相簿")

                    VStack(spacing: 10) {
                        ForEach(manager.albums.sorted { $0.title < $1.title }) { album in
                            albumRow(album)
                        }
                    }
                    .padding(.horizontal, 16)
                }
                .padding(.vertical, 8)
            }
            .background(PMColor.background)
            .navigationBarHidden(true)
        }
        .task { await loadStats() }
    }

    // MARK: - 数据

    private var totalSubtitle: String {
        totalCount > 0
            ? "共 \(formatted(totalCount)) 张 · 本地端侧整理"
            : "端侧整理中…"
    }

    private func loadStats() async {
        // 优先使用「所有照片」智能相簿的资产数；否则用图片资源总数兜底。
        let userLibrary = manager.albums.first { $0.title.contains("所有") || $0.title.contains("最近") || $0.title.lowercased().contains("recents") }
        let total = userLibrary?.assetCount ?? manager.fetchAllImageLocalIdentifiers().count
        let container = AppContainer.shared
        let persons = await container.personRepo.listClusters().count
        let scenes = (await container.sceneRepo.listTags()).count
        await MainActor.run {
            totalCount = total
            personCount = persons
            sceneCount = scenes
        }
    }

    // MARK: - Hero 卡片

    private var heroCard: some View {
        NavigationLink {
            AnalysisProgressView()
        } label: {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 6) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 11, weight: .bold))
                    Text("端侧 AI")
                        .font(.pm(11, weight: .semibold))
                }
                .foregroundStyle(.white.opacity(0.92))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(.white.opacity(0.16), in: Capsule())

                VStack(alignment: .leading, spacing: 6) {
                    Text("已为你整理 \(formatted(totalCount)) 张照片")
                        .font(.pm(18, weight: .bold))
                        .foregroundStyle(.white)
                    Text("识别出 \(personCount) 位人物 · \(sceneCount) 个场景标签")
                        .font(.pm(13, weight: .regular))
                        .foregroundStyle(.white.opacity(0.8))
                }

                HStack {
                    Spacer()
                    Text("查看分析进度")
                        .font(.pm(15, weight: .semibold))
                        .foregroundStyle(.white)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.white)
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                PMColor.accentGradient
                    .overlay(Color.black.opacity(0.12))
            )
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .shadow(color: PMColor.accent.opacity(0.35), radius: 24, y: 8)
            .padding(.horizontal, 20)
        }
        .buttonStyle(.plain)
    }

    // MARK: - 智能整理

    private func smartRow<D: View>(
        icon: String,
        tint: Color,
        title: String,
        subtitle: String,
        @ViewBuilder destination: () -> D
    ) -> some View {
        NavigationLink(destination: destination) {
            HStack(spacing: 12) {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(tint.opacity(0.18))
                    .frame(width: 40, height: 40)
                    .overlay(
                        Image(systemName: icon)
                            .font(.system(size: 18, weight: .medium))
                            .foregroundStyle(tint)
                    )

                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.pm(15, weight: .semibold))
                        .foregroundStyle(PMColor.textPrimary)
                    Text(subtitle)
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

    // MARK: - 相簿列表

    private func sectionTitle(_ text: String) -> some View {
        HStack {
            Text(text)
                .font(.pm(17, weight: .semibold))
                .foregroundStyle(PMColor.textPrimary)
            Spacer()
        }
        .padding(.horizontal, 20)
        .padding(.top, 4)
    }

    private func albumRow(_ album: Album) -> some View {
        let visual = albumVisual(for: album.title)
        return NavigationLink {
            PhotoGridView(
                title: album.title,
                fetchResult: album.fetchResult
            )
        } label: {
            HStack(spacing: 12) {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(visual.color)
                    .frame(width: 40, height: 40)
                    .overlay(
                        Image(systemName: visual.icon)
                            .font(.system(size: 18, weight: .medium))
                            .foregroundStyle(.white.opacity(0.85))
                    )

                VStack(alignment: .leading, spacing: 3) {
                    Text(album.title)
                        .font(.pm(15, weight: .semibold))
                        .foregroundStyle(PMColor.textPrimary)
                    Text("\(formatted(album.assetCount)) 张")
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

    private func albumVisual(for title: String) -> (icon: String, color: Color) {
        let t = title.lowercased()
        if t.contains("收藏") || t.contains("favorite") {
            return ("heart.fill", Color(red: 0.227, green: 0.149, blue: 0.188))
        }
        if t.contains("自拍") || t.contains("selfie") {
            return ("person.crop.square.fill", Color(red: 0.149, green: 0.188, blue: 0.227))
        }
        if t.contains("截屏") || t.contains("screenshot") {
            return ("rectangle.split.2x2.fill", Color(red: 0.149, green: 0.227, blue: 0.180))
        }
        if t.contains("最近") || t.contains("相机") || t.contains("所有") || t.contains("user library") || t.contains("recents") {
            return ("photo.on.rectangle.angled", Color(red: 0.165, green: 0.145, blue: 0.212))
        }
        return ("folder.fill", Color(red: 0.165, green: 0.145, blue: 0.212))
    }

    private func formatted(_ n: Int) -> String {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        return f.string(from: NSNumber(value: n)) ?? "\(n)"
    }
}

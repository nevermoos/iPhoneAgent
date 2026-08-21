// iPhoneAgent · UI Layer
// 照片 Tab（设计稿 02）：浅色背景、顶栏「照片」+ 右上菜单 icon、三段控件（人物/场景/重复）、
// 整理进度白卡 + 人物头像 3 列网格。
//
// 与原 PhotoManager 暗色视觉的差异：移除紫黑色 hero 大卡，改为浅色 hero 进度卡（白底/紫边），
// 段控件采用紫渐变选中态。人物网格头像用真实相册聚类结果（PersonClusterValue + PersonFaceImage）。

import SwiftUI

struct PhotoHomeView: View {
    @StateObject private var personVM = PersonClusterViewModel(
        personRepo: AppContainer.shared.personRepo,
        photoLibrary: PhotoLibraryManager.shared
    )

    /// 当前段：人物 / 场景 / 重复。
    @State private var segment: PhotoSegment = .person
    @State private var sceneCount = 0

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // 顶部「照片」标题 + 右上角「分析照片」按钮固定，不随列表滚动。
                header
                    .padding(.top, 4)
                    .padding(.bottom, 12)

                // 分段控件固定，不随列表滚动。
                segmentControl

                // 仅下方内容区（人物 / 场景 / 重复列表）可滚动。
                ScrollView {
                    peopleSection
                        .padding(.top, 18)
                        .padding(.bottom, 24)
                }
            }
            .background(Theme.background.ignoresSafeArea())
            .navigationBarHidden(true)
        }
        .task { await load() }
    }

    // MARK: - 头部

    private var header: some View {
        HStack {
            Text("照片")
                .font(Theme.fontLargeTitle)
                .foregroundStyle(Theme.textPrimary)
            Spacer()
            // 右上角「分析照片」入口：进入分析详情页（开始/暂停/进度/完成）。
            NavigationLink {
                AnalysisDetailView()
                    .toolbar(.hidden, for: .tabBar)
            } label: {
                Image(systemName: "sparkles")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .frame(width: 40, height: 40)
                    .background(Color.white, in: Circle())
                    .overlay(Circle().stroke(Theme.hairline, lineWidth: 0.8))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("分析照片")
        }
        .padding(.horizontal, Theme.spacing)
    }

    // MARK: - 三段控件

    private var segmentControl: some View {
        HStack(spacing: 8) {
            ForEach(PhotoSegment.allCases) { seg in
                Button {
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.78)) {
                        segment = seg
                    }
                } label: {
                    Text(seg.title)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(segment == seg ? .white : Theme.textPrimary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 38)
                        .background {
                            if segment == seg {
                                Theme.accentGradient
                            } else {
                                Color.white
                            }
                        }
                        .clipShape(Capsule())
                        .overlay(
                            Capsule()
                                .stroke(segment == seg ? .clear : Theme.hairline, lineWidth: 0.8)
                        )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, Theme.spacing)
    }

    // MARK: - 人物区

    @ViewBuilder
    private var peopleSection: some View {
        switch segment {
        case .person:
            peopleGrid
        case .scene:
            sceneSection
        case .duplicate:
            duplicateSection
        }
    }

    private var peopleSectionHeader: some View {
        HStack {
            Text("人物")
                .font(Theme.fontHeadline)
                .foregroundStyle(Theme.textPrimary)
            Spacer()
            Text(personVM.clusters.isEmpty
                 ? "暂无人物"
                 : "\(personVM.clusters.count) 位 · 点击查看相簿")
                .font(Theme.fontCaption)
                .foregroundStyle(Theme.textSecondary)
        }
        .padding(.horizontal, Theme.spacing)
    }

    private var peopleGrid: some View {
        VStack(alignment: .leading, spacing: 14) {
            peopleSectionHeader
            if personVM.isLoading && personVM.clusters.isEmpty {
                HStack {
                    Spacer()
                    ProgressView().tint(Theme.accent)
                    Spacer()
                }
                .padding(.vertical, 30)
            } else if personVM.clusters.isEmpty {
                emptyStateRow(icon: "person.crop.circle.badge.questionmark",
                              title: "尚未识别到人物",
                              message: "授权相册后，等后台分析完成即可在此查看聚类结果。")
            } else {
                LazyVGrid(columns: gridColumns, spacing: 16) {
                    ForEach(personVM.clusters.prefix(12)) { cluster in
                        personTile(cluster)
                    }
                }
                .padding(.horizontal, Theme.spacing)
            }
        }
    }

    private var gridColumns: [GridItem] {
        [GridItem(.flexible(), spacing: 12),
         GridItem(.flexible(), spacing: 12),
         GridItem(.flexible(), spacing: 12)]
    }

    private func personTile(_ cluster: PersonClusterValue) -> some View {
        NavigationLink {
            PersonClusterDetailView(cluster: cluster)
                .toolbar(.hidden, for: .tabBar)
        } label: {
            VStack(spacing: 6) {
                PersonFaceImage(localID: cluster.representativeLocalIdentifier, vm: personVM)
                    .frame(width: 72, height: 72)
                    .clipShape(Circle())
                Text(cluster.displayName ?? "未命名人物")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                Text("\(cluster.memberCount) 张")
                    .font(.system(size: 12, weight: .regular))
                    .foregroundStyle(Theme.textSecondary)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
    }

    private var sceneSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("场景")
                    .font(Theme.fontHeadline)
                    .foregroundStyle(Theme.textPrimary)
                Spacer()
                Text("\(sceneCount) 个标签")
                    .font(Theme.fontCaption)
                    .foregroundStyle(Theme.textSecondary)
            }
            .padding(.horizontal, Theme.spacing)

            // 语义搜索入口：MobileCLIP 可用时显示，点击进入搜索页。
            NavigationLink {
                SemanticSearchView()
                    .toolbar(.hidden, for: .tabBar)
            } label: {
                HStack(spacing: 12) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Theme.accent.opacity(0.12))
                            .frame(width: 40, height: 40)
                        Image(systemName: "magnifyingglass")
                            .foregroundStyle(Theme.accent)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text("语义搜索")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Theme.textPrimary)
                        Text("用一句话描述找到照片")
                            .font(Theme.fontCaption)
                            .foregroundStyle(Theme.textSecondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .foregroundStyle(Theme.textTertiary)
                }
                .padding(14)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(Theme.hairline, lineWidth: 0.8)
                )
                .padding(.horizontal, Theme.spacing)
            }
            .buttonStyle(.plain)

            if sceneCount == 0 {
                emptyStateRow(icon: "mountain.2.fill",
                              title: "还没有场景标签",
                              message: "等后台分析完成后，按场景会自动分类。")
            } else {
                Text("场景分类将出现在这里。")
                    .font(Theme.fontCaption)
                    .foregroundStyle(Theme.textSecondary)
                    .padding(.horizontal, Theme.spacing)
            }
        }
    }

    private var duplicateSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("重复")
                    .font(Theme.fontHeadline)
                    .foregroundStyle(Theme.textPrimary)
                Spacer()
                Text("清理以释放空间")
                    .font(Theme.fontCaption)
                    .foregroundStyle(Theme.textSecondary)
            }
            .padding(.horizontal, Theme.spacing)

            NavigationLink {
                DuplicateCleanupView()
                    .toolbar(.hidden, for: .tabBar)
            } label: {
                HStack(spacing: 12) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Theme.accent.opacity(0.12))
                            .frame(width: 40, height: 40)
                        Image(systemName: "rectangle.on.rectangle")
                            .foregroundStyle(Theme.accent)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text("查看重复 / 相似")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Theme.textPrimary)
                        Text("清理后可释放存储")
                            .font(Theme.fontCaption)
                            .foregroundStyle(Theme.textSecondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .foregroundStyle(Theme.textTertiary)
                }
                .padding(14)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(Theme.hairline, lineWidth: 0.8)
                )
                .padding(.horizontal, Theme.spacing)
            }
            .buttonStyle(.plain)
        }
    }

    private func emptyStateRow(icon: String, title: String, message: String) -> some View {
        VStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 28, weight: .medium))
                .foregroundStyle(Theme.textSecondary)
            Text(title)
                .font(Theme.fontBody)
                .foregroundStyle(Theme.textPrimary)
            Text(message)
                .font(Theme.fontCaption)
                .foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 30)
    }

    // MARK: - 数据加载

    private func load() async {
        await personVM.reload()
        let scenes = await AppContainer.shared.sceneRepo.listTags()
        await MainActor.run {
            sceneCount = scenes.count
        }
    }
}

// MARK: - 段控件枚举

private enum PhotoSegment: String, CaseIterable, Identifiable {
    case person, scene, duplicate
    var id: String { rawValue }
    var title: String {
        switch self {
        case .person: return "人物"
        case .scene: return "场景"
        case .duplicate: return "重复"
        }
    }
}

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
    /// 场景标签列表（按成员数降序），点击进入对应场景相册。
    @State private var sceneTags: [SceneTagValue] = []
    /// 照片 Tab 内部导航路径：空 = 一级页面（显示 Tab 栏），非空 = 进入二/三级页面（隐藏 Tab 栏）。
    @State private var path = NavigationPath()

    var body: some View {
        NavigationStack(path: $path) {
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
            .navigationDestination(for: PhotoRoute.self) { route in
                switch route {
                case .analysisDetail:
                    AnalysisDetailView()
                case .personClusterDetail(let cluster):
                    PersonClusterDetailView(cluster: cluster)
                case .sceneAlbum(let tag):
                    SceneAlbumView(tag: tag)
                        .toolbar(.hidden, for: .tabBar)
                case .semanticSearch:
                    SemanticSearchView()
                        .toolbar(.hidden, for: .tabBar)
                case .duplicateCleanup:
                    DuplicateCleanupView()
                }
            }
        }
        // 一级页面（path 为空）显示 Tab 栏；进入二/三级页面（path 非空）自动隐藏，返回一级恢复。
        .toolbar(path.isEmpty ? .visible : .hidden, for: .tabBar)
        .task { await load() }
        // 从二级页面（分析/人物/场景）返回一级页面时刷新数据：
        // 分析完成后人物聚类与场景标签会更新，返回时需重新加载。
        .onChange(of: path) { _, newPath in
            if newPath.isEmpty {
                Task { await load() }
            }
        }
    }

    // MARK: - 头部

    private var header: some View {
        HStack {
            Text("照片")
                .font(Theme.fontLargeTitle)
                .foregroundStyle(Theme.textPrimary)
            Spacer()
            // 右上角「分析照片」入口：进入分析详情页（开始/暂停/进度/完成）。
            NavigationLink(value: PhotoRoute.analysisDetail) {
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
                    // 展示全部聚类人物（与人脉「从相册聚类」的数量保持一致）。
                    ForEach(personVM.clusters) { cluster in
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
        NavigationLink(value: PhotoRoute.personClusterDetail(cluster)) {
            VStack(spacing: 6) {
                // 人脸裁切头像（与人脉「相册聚类添加人物」同款视觉：人脸特写，非整图）。
                PersonFaceCropImage(cluster: cluster, vm: personVM)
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
                Text(sceneTags.isEmpty
                     ? "暂无标签"
                     : "\(sceneTags.count) 个标签")
                    .font(Theme.fontCaption)
                    .foregroundStyle(Theme.textSecondary)
            }
            .padding(.horizontal, Theme.spacing)

            // 语义搜索入口：MobileCLIP 可用时显示，点击进入搜索页。
            NavigationLink(value: PhotoRoute.semanticSearch) {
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

            // 场景标签网格：分析完成后按标签浏览归类照片。
            if sceneTags.isEmpty {
                emptyStateRow(icon: "mountain.2.fill",
                              title: "还没有场景标签",
                              message: "点击右上角 ✨ 开始分析，完成后照片会按场景自动分类。")
            } else {
                LazyVGrid(columns: gridColumns, spacing: 16) {
                    ForEach(sceneTags) { tag in
                        sceneTile(tag)
                    }
                }
                .padding(.horizontal, Theme.spacing)
            }
        }
    }

    /// 场景标签卡：渐变封面 + 标签名 + 照片数，点击进入该标签的相册。
    private func sceneTile(_ tag: SceneTagValue) -> some View {
        NavigationLink(value: PhotoRoute.sceneAlbum(tag)) {
            VStack(spacing: 6) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Self.sceneGradient(for: tag.label))
                    Image(systemName: Self.sceneIcon(for: tag.label))
                        .font(.system(size: 26, weight: .medium))
                        .foregroundStyle(.white.opacity(0.92))
                }
                .frame(width: 72, height: 72)

                Text(tag.label)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                Text("\(tag.memberCount) 张")
                    .font(.system(size: 12, weight: .regular))
                    .foregroundStyle(Theme.textSecondary)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
    }

    /// 按标签关键词映射贴合语义的 SF Symbol（未命中时回退 photo.fill）。
    private static func sceneIcon(for label: String) -> String {
        let table: [(keywords: [String], icon: String)] = [
            (["人物", "自拍", "合影", "合影", "单人", "合照"], "person.2.fill"),
            (["风景", "山", "海", "湖", "日落", "晚霞", "夕阳", "自然", "森林", "海滩"], "mountain.2.fill"),
            (["城市", "建筑", "街道", "夜景"], "building.2.fill"),
            (["美食", "食物", "餐", "咖啡", "甜品", "饮品"], "fork.knife"),
            (["运动", "健身", "跑步", "瑜伽", "球"], "figure.run"),
            (["旅行", "度假", "景点", "观光"], "airplane"),
            (["宠物", "猫", "狗", "动物"], "pawprint.fill"),
            (["花", "植物", "绿植", "花园"], "leaf.fill"),
            (["截图", "屏幕", "录屏"], "rectangle.on.rectangle"),
            (["文档", "笔记", "手写", "文字"], "doc.text.fill"),
            (["天空", "云", "蓝天", "星空", "银河"], "cloud.sun.fill"),
            (["雪", "冬季", "冰"], "snowflake"),
            (["雨天", "雨", "水滴"], "cloud.rain.fill"),
            (["生日", "庆祝", "派对", "蛋糕"], "gift.fill"),
            (["夜间", "夜晚", "晚上", "黄昏"], "moon.stars.fill"),
            (["早晨", "清晨", "日出", "黎明"], "sunrise.fill"),
            (["室内", "家", "房间", "客厅"], "house.fill"),
            (["车", "汽车", "驾驶", "公路"], "car.fill"),
            (["沙滩", "游泳", "泳池", "水上"], "figure.pool.swim"),
            (["纪念品", "礼物", "购物"], "bag.fill")
        ]
        for entry in table where entry.keywords.contains(where: { label.contains($0) }) {
            return entry.icon
        }
        return "photo.fill"
    }

    /// 标签封面渐变（按 label hash 从调色板稳定取色）。
    private static func sceneGradient(for label: String) -> LinearGradient {
        let palette: [LinearGradient] = [
            LinearGradient(colors: [Color(red: 0.55, green: 0.45, blue: 0.95), Color(red: 0.40, green: 0.35, blue: 0.85)],
                           startPoint: .topLeading, endPoint: .bottomTrailing),
            LinearGradient(colors: [Color(red: 0.30, green: 0.72, blue: 0.65), Color(red: 0.22, green: 0.58, blue: 0.62)],
                           startPoint: .topLeading, endPoint: .bottomTrailing),
            LinearGradient(colors: [Color(red: 0.98, green: 0.62, blue: 0.42), Color(red: 0.92, green: 0.45, blue: 0.45)],
                           startPoint: .topLeading, endPoint: .bottomTrailing),
            LinearGradient(colors: [Color(red: 0.38, green: 0.56, blue: 0.93), Color(red: 0.30, green: 0.42, blue: 0.82)],
                           startPoint: .topLeading, endPoint: .bottomTrailing),
            LinearGradient(colors: [Color(red: 0.90, green: 0.56, blue: 0.76), Color(red: 0.72, green: 0.42, blue: 0.68)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
        ]
        let idx = abs(label.hashValue) % palette.count
        return palette[idx]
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

            NavigationLink(value: PhotoRoute.duplicateCleanup) {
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
            sceneTags = scenes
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

// MARK: - 照片 Tab 导航路由

/// 照片 Tab 一级页面（PhotoHomeView）到二级页面的导航值。
/// 通过 `NavigationStack(path:)` + `navigationDestination(for: PhotoRoute.self)`
/// 统一注册目的地，外层用 `path.isEmpty` 控制底部 Tab 栏显隐：
/// 一级页面显示 Tab 栏，二/三级页面（path 非空）自动隐藏，返回一级恢复。
enum PhotoRoute: Hashable {
    case analysisDetail
    case personClusterDetail(PersonClusterValue)
    case sceneAlbum(SceneTagValue)
    case semanticSearch
    case duplicateCleanup
}

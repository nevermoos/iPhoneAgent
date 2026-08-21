// iPhoneAgent · UI Layer
// 应用根视图（4 Tab：聊天 / 照片 / 人脉 / 设置），使用系统 TabView 自带 tab bar，
// 选中态通过 .tint(Theme.accent) 设为紫色。
//
// 聊天：端侧 AI 对话（浅色 Theme）。
// 照片：本地照片智能整理（浅色 PhotoHomeView，替代原暗色 AlbumListView）。
// 人脉：联系人关系库（浅色 PersonHomeView）。
// 设置：浅色 SettingsHomeView（独立 Tab）。

import SwiftUI
import SwiftData

struct RootTabView: View {
    @State private var environment: RelateoEnvironment
    @State private var libraryPath = NavigationPath()
    @State private var selectedTab: AppTab = .chat

    init() {
        _environment = State(initialValue: RelateoEnvironment())
    }

    var body: some View {
        TabView(selection: $selectedTab) {
            ContentView()
                .tabItem { Label(AppTab.chat.title, systemImage: AppTab.chat.icon) }
                .tag(AppTab.chat)
            PhotoHomeView()
                .tabItem { Label(AppTab.photo.title, systemImage: AppTab.photo.icon) }
                .tag(AppTab.photo)
            personLibraryTab
                .tabItem { Label(AppTab.contacts.title, systemImage: AppTab.contacts.icon) }
                .tag(AppTab.contacts)
            SettingsHomeView()
                .tabItem { Label(AppTab.settings.title, systemImage: AppTab.settings.icon) }
                .tag(AppTab.settings)
        }
        .tint(Theme.accent)
        .task { await bootstrap() }
    }

    private var personLibraryTab: some View {
        NavigationStack(path: $libraryPath) {
            PersonHomeView(path: $libraryPath)
                .navigationDestination(for: Route.self) { route in
                    destination(for: route)
                }
        }
        .environment(environment)
        .modelContainer(environment.modelContainer)
        // 一级页面（path 为空）显示 Tab 栏；进入二级/三级页面（path 非空）自动隐藏，返回一级恢复。
        .toolbar(libraryPath.isEmpty ? .visible : .hidden, for: .tabBar)
    }

    @ViewBuilder
    private func destination(for route: Route) -> some View {
        Group {
            switch route {
            case .personDetail(let id):
                PersonHomeDetailView(personID: id)
            case .personEdit(let id):
                PersonEditView(personID: id)
            case .photoClusterResult(let clusters):
                PhotoClusterResultView(clusters: clusters, path: $libraryPath)
            case .aiAnalysisImport:
                AIAnalysisImporterView()
            case .addSource:
                AddSourceView(path: $libraryPath)
            case .relationshipGraph:
                RelationshipGraphView()
            case .settings:
                // 设计稿 06 把设置独立为 Tab，因此通过 Route 跳转 settings 的入口已废弃。
                // 保留此分支以兼容旧代码导航（不会被正常触发）。
                SettingsHomeView()
            case .personSearch:
                PersonSearchView()
            }
        }
        // 进入二级/三级页面时隐藏底部 Tab 栏，返回一级页面自动恢复。
        .toolbar(.hidden, for: .tabBar)
    }

    private func bootstrap() async {
        await withCheckedContinuation { continuation in
            PhotoLibraryManager.shared.requestAccess { _ in
                continuation.resume()
            }
        }
        _ = await AppContainer.shared.progressRepo.load()
    }
}

// MARK: - Tab 枚举（与设计稿顺序一致）

enum AppTab: Hashable {
    case chat, photo, contacts, settings

    var title: String {
        switch self {
        case .chat:     return "聊天"
        case .photo:    return "照片"
        case .contacts: return "人脉"
        case .settings: return "设置"
        }
    }

    var icon: String {
        switch self {
        case .chat:     return "bubble.left.and.bubble.right.fill"
        case .photo:    return "photo.on.rectangle.angled"
        case .contacts: return "person.2.fill"
        case .settings: return "gearshape.fill"
        }
    }
}

// iPhoneAgent · UI Layer
// 应用根视图（首屏即底部 Tab 栏）：聊天 / 相册 / 人脉设置。
// 聊天：端侧 AI 对话（原浅色设计）；相册：本地照片智能整理（迁移自 PhotoManager 的暗色视觉）；
// 人脉设置：人脉关系库（迁移自 relateo 的浅色视觉）为主，设置页由人脉库顶栏齿轮进入。

import SwiftUI
import SwiftData

struct RootTabView: View {
    /// 人脉库 DI 容器（SwiftData 容器 + 各本地服务）。
    @State private var environment: RelateoEnvironment
    /// 人脉设置 Tab 的导航栈。
    @State private var libraryPath = NavigationPath()

    init() {
        let env = RelateoEnvironment()
        _environment = State(initialValue: env)
    }

    var body: some View {
        TabView {
            // 1) 聊天：端侧 AI 对话。
            ContentView()
                .tabItem { Label("聊天", systemImage: "bubble.left.and.bubble.right.fill") }

            // 2) 相册：本地照片端侧智能整理（暗色视觉）。
            AlbumListView()
                .preferredColorScheme(.dark)
                .tabItem { Label("相册", systemImage: "photo.on.rectangle.angled") }

            // 3) 人脉设置：人脉关系库为主，设置页由顶栏齿轮进入（浅色视觉）。
            NavigationStack(path: $libraryPath) {
                PersonLibraryView(path: $libraryPath)
                    .navigationDestination(for: Route.self) { route in
                        destination(for: route)
                    }
            }
            .environment(environment)
            .modelContainer(environment.modelContainer)
            .tabItem { Label("人脉设置", systemImage: "person.2.fill") }
        }
        .tint(Theme.accent)
        .task { await bootstrap() }
    }

    /// 人脉设置 Tab 内的路由目的地。
    @ViewBuilder
    private func destination(for route: Route) -> some View {
        switch route {
        case .personDetail(let id):
            PersonDetailView(personID: id)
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
            SettingsView()
        }
    }

    /// 启动时一次性完成：申请相册权限并加载智能相簿，预热分析进度。
    private func bootstrap() async {
        await withCheckedContinuation { continuation in
            PhotoLibraryManager.shared.requestAccess { _ in
                continuation.resume()
            }
        }
        _ = await AppContainer.shared.progressRepo.load()
    }
}

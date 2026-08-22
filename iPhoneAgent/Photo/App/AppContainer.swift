// AppContainer.swift
// 依赖注入容器：组装持久化、设置、端侧模型、仓储与调度器，作为全局唯一入口。
// 视图层通过 AppContainer.shared 获取所需依赖；单元测试可独立构造子组件（in-memory）。

import Foundation

final class AppContainer {

    /// 全局共享实例（首次访问时完成全部依赖装配）。
    static let shared = AppContainer()

    // MARK: - 核心依赖

    let persistence: PersistenceController
    let settings: AppSettings
    let mlProvider: MLModelProvider

    // MARK: - 仓储

    let photoRepo: PhotoAnalysisRepository
    let personRepo: PersonClusterRepository
    let sceneRepo: SceneTagRepository
    let duplicateRepo: DuplicateRepository
    let progressRepo: AnalysisProgressRepository

    // MARK: - 服务

    /// 语义搜索服务（Chinese-CLIP 可用时启用，nil 时 UI 门控关闭）。
    let semanticSearch: SemanticSearchService

    // MARK: - 分析管线与调度

    let pipeline: AnalysisPipeline
    let scheduler: AnalysisScheduler

    // MARK: - 初始化

    private init(inMemory: Bool = false) {
        self.persistence = PersistenceController(inMemory: inMemory)
        self.settings = AppSettings()
        self.mlProvider = MLModelProvider.shared

        self.photoRepo = CoreDataPhotoAnalysisRepository(controller: persistence)
        self.personRepo = CoreDataPersonClusterRepository(controller: persistence)
        self.sceneRepo = CoreDataSceneTagRepository(controller: persistence)
        self.duplicateRepo = CoreDataDuplicateRepository(controller: persistence)
        self.progressRepo = CoreDataAnalysisProgressRepository(controller: persistence)

        self.pipeline = AnalysisPipeline(
            photoRepo: photoRepo,
            personRepo: personRepo,
            sceneRepo: sceneRepo,
            duplicateRepo: duplicateRepo,
            progressRepo: progressRepo,
            mlProvider: mlProvider,
            settings: settings,
            photoLibrary: PhotoLibraryManager.shared
        )

        self.scheduler = AnalysisScheduler(
            pipeline: pipeline,
            progressRepo: progressRepo,
            settings: settings
        )

        // 语义搜索服务：Chinese-CLIP text encoder（原生中文）可用时启用。
        let textEncoder = ChineseCLIPTextEncoder()
        self.semanticSearch = SemanticSearchService(
            textEncoder: textEncoder,
            photoRepo: photoRepo
        )

        // 同步模型加载状态，供「分析」页与「设置」页展示。
        settings.modelLoaded = mlProvider.modelLoaded
    }

    /// 测试辅助：构造 in-memory 容器，避免污染真实数据库。
    static func makeForTesting() -> AppContainer {
        AppContainer(inMemory: true)
    }
}

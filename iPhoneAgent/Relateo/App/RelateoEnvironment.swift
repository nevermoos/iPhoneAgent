import SwiftData
import Foundation
import Observation

/// 人脉库依赖注入（DI）容器（迁移自 relateo，重命名避免与 iPhoneAgent 全局 AppEnvironment 冲突）。
///
/// 集中持有 `ModelContainer` 与主上下文，以及人脉库所需的本地服务实现单例。
/// 使用 `@Observable` 以便通过 `@Environment(RelateoEnvironment.self)` 注入并被视图观察。
@MainActor
@Observable
final class RelateoEnvironment {
    /// 全局单例引用（人脉库模块内使用）。
    static var shared: RelateoEnvironment!

    /// SwiftData 持久化容器。
    let modelContainer: ModelContainer

    /// 主线程上下文（供 ViewModel 写库使用）。
    var mainContext: ModelContext { modelContainer.mainContext }

    // MARK: - 服务单例（协议类型，可插拔）

    let faceClusterService: FaceClusterService
    let ocrService: OCRService
    let contactsService: ContactsImportService
    let permissionService: PermissionService

    /// 启动时的存储错误信息。
    var bootError: String?

    /// 人脉库使用的 AI 服务：纯本地 `NaturalLanguage` 启发式实现，零网络、iOS 17 可用。
    var aiService: AIService {
        LocalAIService()
    }

    init() {
        let schema = Schema([
            Person.self,
            Tag.self,
            PersonImage.self,
            PersonMoment.self,
            SourceMeta.self
        ])
        let configuration = ModelConfiguration("Relateo", schema: schema, isStoredInMemoryOnly: false)
        do {
            modelContainer = try ModelContainer(for: schema, configurations: [configuration])
        } catch {
            Self.deleteLegacyStores()
            do {
                modelContainer = try ModelContainer(for: schema, configurations: [configuration])
            } catch {
                let memoryConfig = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
                modelContainer = try! ModelContainer(for: schema, configurations: [memoryConfig])
                bootError = "数据存储初始化失败，已临时降级为内存存储（重启后数据不会保留）。\n\(error.localizedDescription)"
            }
        }

        faceClusterService = LocalFaceClusterService()
        ocrService = LocalOCRService()
        contactsService = LocalContactsImportService()
        permissionService = LocalPermissionService()
        Self.shared = self
    }

    private static func deleteLegacyStores() {
        let fm = FileManager.default
        guard let dir = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return }
        guard let contents = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else { return }
        for url in contents where url.lastPathComponent.hasSuffix(".store") || url.lastPathComponent.contains(".store-") {
            try? fm.removeItem(at: url)
        }
    }
}

extension ModelContainer {
    /// 仅供 SwiftUI 预览使用的内存容器。
    @MainActor
    static var preview: ModelContainer = {
        let schema = Schema([
            Person.self,
            Tag.self,
            PersonImage.self,
            PersonMoment.self,
            SourceMeta.self
        ])
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        return try! ModelContainer(for: schema, configurations: [configuration])
    }()
}

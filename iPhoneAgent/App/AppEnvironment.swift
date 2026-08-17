// iPhoneAgent · App Layer
// 依赖装配（DI）单例：集中创建模型管理器 / 服务 / 工具分发器 / 存储，
// 并提供 ChatManager 的取/建工厂，供 UI 与 Siri 意图共用。
//
// 引擎运行时切换的唯一出口：AppEnvironment.currentEngine 计算属性。
// 引擎选择策略：
//   - .gemma：mlx-swift-lm 已链接且已下载启用模型 → 真实 MLX 推理；否则级联回退。
//   - .apple：iOS 26+ Apple Foundation Models 可用 → 真实端侧推理；否则回退 Mock。
//   - .mock：演示引擎。
// 回退时通过 effectiveEngineStatus 暴露原因，供 UI 标注「演示引擎（回退）」。

import Foundation
import Observation

@MainActor
final class AppEnvironment {
    static let shared = AppEnvironment()

    let modelManager: ModelManager
    let health: HealthServicing
    let photo: PhotoServicing
    let vision: VisionServicing
    let location: LocationServicing
    let store: ConversationStore
    let dispatcher: ToolDispatcher

    /// 运行时引擎切换的唯一出口：按持久化选择解析，不可用时级联回退。
    var currentEngine: LocalModelEngine { resolveEngine().engine }

    /// 当前生效引擎及其状态（供 UI 显示「是否回退 / 原因」）。
    var effectiveEngineStatus: EngineStatus { resolveEngine().status }

    /// 兼容别名（全工程仅本文件引用 .engine，保留以稳妥）。
    @available(*, deprecated, message: "用 currentEngine")
    var engine: LocalModelEngine { currentEngine }

    /// 活跃会话的 ChatManager 缓存，便于 Siri 复用。
    private var managers: [UUID: ChatManager] = [:]

    private init() {
        self.modelManager = ModelManager()
        self.health = HealthService()
        self.photo = PhotoService()
        self.vision = VisionService()
        self.location = LocationService()
        self.store = ConversationStore()
        self.dispatcher = ToolDispatcher(health: health, photo: photo, vision: vision, location: location)
    }

    // MARK: - 引擎解析

    /// 解析当前生效引擎与状态。解析顺序：用户选择 → 真实引擎 → Apple → Mock 回退。
    private func resolveEngine() -> (engine: LocalModelEngine, status: EngineStatus) {
        switch EngineSettings.shared.selected {
        case .gemma:
            // MLX 已链接 且 已下载并启用模型 → 真实 MLX 推理
            if isMLXLinked,
               let id = modelManager.enabledModelID,
               let path = modelManager.weightsPath(for: id) {
                return (GemmaMLXEngine(weightsPath: path), .active(name: "MLX 本地 · \(id)"))
            }
            // 回退：Apple 端侧（若可用）
            if let apple = makeAppleOnDeviceEngineIfAvailable() {
                let reason = isMLXLinked ? "未下载/启用 MLX 模型，已回退 Apple 端侧" : "未链接 MLX 包，已回退 Apple 端侧"
                return (apple, .fallback(name: apple.displayName, reason: reason))
            }
            let reason = isMLXLinked ? "未下载/启用 MLX 模型，且 Apple 端侧不可用" : "未链接 MLX 包，且 Apple 端侧不可用"
            return (MockModelEngine(), .fallback(name: MockModelEngine().displayName, reason: reason))
        case .apple:
            if let engine = makeAppleOnDeviceEngineIfAvailable() {
                return (engine, .active(name: engine.displayName))
            }
            return (MockModelEngine(), .fallback(name: MockModelEngine().displayName, reason: "当前系统不支持 Apple 端侧模型（需 iOS 26+ 并开启 Apple Intelligence）"))
        case .mock:
            return (MockModelEngine(), .active(name: MockModelEngine().displayName))
        }
    }

    func newConversation() -> Conversation {
        Conversation(title: "新对话")
    }

    /// 为指定对话创建或复用 ChatManager；id 为 nil 或找不到时新建。
    func manager(for id: UUID?) -> ChatManager {
        if let id, let existing = managers[id] { return existing }
        let conversation: Conversation
        if let id, let found = (try? store.loadAll())?.first(where: { $0.id == id }) {
            conversation = found
        } else {
            conversation = newConversation()
            try? store.save(conversation)
        }
        return makeManager(conversation: conversation)
    }

    /// 为 Siri / “新建对话”创建全新 ChatManager。
    func managerForNew() -> ChatManager {
        let conversation = newConversation()
        try? store.save(conversation)
        return makeManager(conversation: conversation)
    }

    private func makeManager(conversation: Conversation) -> ChatManager {
        let session = AgentSession(conversation: conversation)
        let cm = ChatManager(session: session, engine: currentEngine,
                             toolDispatcher: dispatcher, store: store)
        session.chatManager = cm
        managers[conversation.id] = cm
        return cm
    }
}

// MARK: - 引擎状态

/// 描述当前生效引擎是否为用户主动选择，还是因不可用而回退。
enum EngineStatus: Equatable {
    /// 正常生效，name 为引擎展示名。
    case active(name: String)
    /// 因不可用而回退，name 为回退引擎展示名，reason 为回退原因。
    case fallback(name: String, reason: String)

    var isFallback: Bool {
        if case .fallback = self { return true }
        return false
    }
    var displayName: String {
        switch self {
        case .active(let name), .fallback(let name, _): return name
        }
    }
}

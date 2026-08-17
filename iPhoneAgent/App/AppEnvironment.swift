// iPhoneAgent · App Layer
// 依赖装配（DI）单例：集中创建模型管理器 / 服务 / 工具分发器 / 存储，
// 并提供 ChatManager 的取/建工厂，供 UI 与 Siri 意图共用。
//
// 引擎运行时切换的唯一出口：AppEnvironment.currentEngine 计算属性。
// 切换真实 Gemma 引擎：开启 ENABLE_GEMMA_MLX 编译条件。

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

    /// 运行时引擎切换的唯一出口：按持久化选择解析，
    /// 不可用（未下载 / 旧系统 / 未开启）时回退 Mock。
    var currentEngine: LocalModelEngine {
        switch EngineSettings.shared.selected {
        case .apple:
            if let engine = makeAppleOnDeviceEngineIfAvailable() { return engine }
            return MockModelEngine()
        case .gemma:
            #if ENABLE_GEMMA_MLX
            if let id = modelManager.enabledModelID,
               let path = modelManager.weightsPath(for: id) {
                return GemmaMLXEngine(weightsPath: path)
            }
            #endif
            return MockModelEngine()
        case .mock:
            return MockModelEngine()
        }
    }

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

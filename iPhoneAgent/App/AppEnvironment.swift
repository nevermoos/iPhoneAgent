// iPhoneAgent · App Layer
// 依赖装配（DI）单例：集中创建引擎 / 服务 / 工具分发器 / 存储，
// 并提供 ChatManager 的取/建工厂，供 UI 与 Siri 意图共用。
//
// 切换真实 Gemma 引擎的唯一入口：开启 ENABLE_GEMMA_MLX 编译条件。

import Foundation
import Observation

@MainActor
final class AppEnvironment {
    static let shared = AppEnvironment()

    let engine: LocalModelEngine
    let health: HealthServicing
    let photo: PhotoServicing
    let vision: VisionServicing
    let store: ConversationStore
    let dispatcher: ToolDispatcher

    /// 活跃会话的 ChatManager 缓存，便于 Siri 复用。
    private var managers: [UUID: ChatManager] = [:]

    private init() {
        #if ENABLE_GEMMA_MLX
        self.engine = GemmaMLXEngine()
        #else
        self.engine = MockModelEngine()
        #endif
        self.health = HealthService()
        self.photo = PhotoService()
        self.vision = VisionService()
        self.store = ConversationStore()
        self.dispatcher = ToolDispatcher(health: health, photo: photo, vision: vision)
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
        let cm = ChatManager(session: session, engine: engine,
                             toolDispatcher: dispatcher, store: store)
        session.chatManager = cm
        managers[conversation.id] = cm
        return cm
    }
}

// iPhoneAgent · App Layer
// 依赖装配（DI）单例：集中创建模型管理器 / 服务 / 工具分发器 / 存储，
// 并提供 ChatManager 的取/建工厂，供 UI 与 Siri 意图共用。
//
// 引擎运行时切换的唯一出口：AppEnvironment.currentEngine 计算属性。
// 引擎选择策略（由 EngineSettings.active 决定，不再提供演示引擎）：
//   - .apple：iOS 26+ Apple Foundation Models 可用 → 真实端侧推理；否则不可用。
//   - .local(id)：mlx-swift-lm 已链接且已下载模型存在 → 真实 MLX 推理；
//     否则根据情况标记为「不可用 / 不支持（未集成 MLX）」，绝不会回退到演示数据。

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

    /// 运行时引擎切换的唯一出口：按持久化选择解析，不可用时给出原因而非回退。
    var currentEngine: LocalModelEngine { resolveEngine().engine }

    /// 当前生效引擎及其状态（供 UI 显示是否可用 / 原因）。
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

    /// 解析当前生效引擎与状态。激活引擎来自 EngineSettings.active：
    /// Apple 端侧（若可用）或某个已下载启用的本地模型（MLX 真实推理）。
    /// 任何不可用时返回占位引擎并给出原因，绝不回退到演示数据。
    private func resolveEngine() -> (engine: LocalModelEngine, status: EngineStatus) {
        switch EngineSettings.shared.active {
        case .apple:
            if let engine = makeAppleOnDeviceEngineIfAvailable() {
                return (engine, .active(name: engine.displayName))
            }
            return (NoopEngine(), .unavailable(reason: "当前设备不支持 Apple 端侧模型（需 iOS 26+ 并开启 Apple Intelligence）。请到「本地模型」下载并启用一个本地模型作为推理引擎。"))

        case .local(let id):
            guard let path = modelManager.weightsPath(for: id) else {
                return (NoopEngine(), .unavailable(reason: "所选本地模型文件缺失，请重新下载，或在「已下载模型」中重新启用。"))
            }
            guard isMLXLinked else {
                return (NoopEngine(), .unsupported(reason: "当前构建未集成 MLX 推理内核，无法运行本地模型。请在 Xcode 添加 mlx-swift-lm 与 huggingface/swift-transformers，并勾选 MLXLLM / MLXLMCommon / Tokenizers 三个框架。"))
            }
            let name = modelManager.catalog.first(where: { $0.id == id })?.displayName ?? "MLX 本地模型"
            return (GemmaMLXEngine(weightsPath: path), .active(name: name))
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
        // engine 不再固定注入：ChatManager 每轮对话动态解析 currentEngine，
        // 这样启用/切换模型后已有对话也能立即用上新引擎。
        let cm = ChatManager(session: session, engine: nil,
                             toolDispatcher: dispatcher, store: store)
        session.chatManager = cm
        managers[conversation.id] = cm
        return cm
    }
}

// MARK: - 引擎状态

/// 描述当前生效引擎的状态，供 UI 标注。
enum EngineStatus: Equatable {
    /// 正常生效，name 为引擎展示名。
    case active(name: String)
    /// 未配置可用引擎（所选模型缺失、Apple 端侧不可用等）。
    case unavailable(reason: String)
    /// 当前构建未集成 MLX 推理内核，本地模型无法运行。
    case unsupported(reason: String)

    /// 是否已配置可运行的引擎。
    var isOperational: Bool {
        if case .active = self { return true }
        return false
    }

    var displayName: String {
        switch self {
        case .active(let name): return name
        case .unavailable: return "未启用本地模型"
        case .unsupported: return "本地模型不可用"
        }
    }

    var reason: String? {
        switch self {
        case .active: return nil
        case .unavailable(let r): return r
        case .unsupported(let r): return r
        }
    }
}

/// 占位引擎：当没有任何可用引擎时返回。generate 直接抛出，避免回退到演示数据。
private struct NoopEngine: LocalModelEngine {
    let id = "noop"
    let displayName = "未配置引擎"

    func isReady() async -> Bool { false }

    func load() async throws {
        throw AgentError.engineUnavailable("未配置可用的推理引擎。请在设置中选择 Apple 端侧模型，或下载并启用一个本地模型。")
    }

    func generate(messages: [ModelMessage], config: ModelConfig) -> AsyncThrowingStream<ModelChunk, Error> {
        AsyncThrowingStream { continuation in
            continuation.finish(throwing: AgentError.engineUnavailable("未配置可用的推理引擎，无法生成回复。"))
        }
    }
}

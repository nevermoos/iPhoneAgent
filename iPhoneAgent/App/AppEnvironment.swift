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
    ///
    /// 关键修复（针对先前「MLX 模型加载失败」误导性错误）：
    /// ModelManager.enabledModelID 与 EngineSettings.shared.active 可能因为 UI 路径不同
    /// （SettingsView picker 直接改 EngineSettings；DownloadedModelsView 开关经过 enable(id)）
    /// 而短暂不一致。这里**优先以 ModelManager.enabledModelID 为准**，因为它本身代表
    /// 「用户在已下载模型列表里点过启用」，这是更精准的激活事实。
    /// EngineSettings.active 仅作为兜底（说明用户上次选的是哪个分类）。
    ///
    /// 完整性约束：启用本地模型前**必须**先校验关键文件（config.json / *.safetensors / 词元器）
    /// 真实存在。否则即便权重目录存在，也返回 `.unsupported` 并给出「删除后重新下载」的明确指引——
    /// 让用户在 UI 上看到的不再是「引擎可用」但推理必失败的假象。
    private func resolveEngine() -> (engine: LocalModelEngine, status: EngineStatus) {
        // 1) 优先 ModelManager.enabledModelID（事实源）。
        if let id = modelManager.enabledModelID,
           modelManager.isDownloaded(id),
           let path = modelManager.weightsPath(for: id) {
            if let missing = firstMissingCriticalFile(at: path) {
                // 关键修复：标记内存中的「启用态」与持久化都不应继续指向残缺模型；
                // 主动清理 enable 持久化，避免下次启动再复活。
                modelManager.disable(id)
                return (NoopEngine(), .unsupported(reason:
                    "已选中的本地模型「\(displayName(forModelID: id))」文件不完整（缺少 \(missing)）。" +
                    "请到「设置 → 已下载模型」删除该模型后重新下载。"
                ))
            }
            guard isMLXLinked else {
                return (NoopEngine(), .unsupported(reason:
                    Self.mlxUnavailableReason(modelName: displayName(forModelID: id))
                ))
            }
            let name = displayName(forModelID: id)
            return (GemmaMLXEngine(weightsPath: path), .active(name: name))
        }

        // 2) 兜底走 EngineSettings.active（首次启动 / 仅由 picker 修改 active 时）。
        switch EngineSettings.shared.active {
        case .apple:
            if let engine = makeAppleOnDeviceEngineIfAvailable() {
                return (engine, .active(name: engine.displayName))
            }
            return (NoopEngine(), .unavailable(reason:
                "当前设备不支持 Apple 端侧模型（需 iOS 26+ 并开启 Apple Intelligence）。" +
                "请到「本地模型」下载并启用一个本地模型作为推理引擎。"
            ))

        case .local(let id):
            guard let path = modelManager.weightsPath(for: id) else {
                return (NoopEngine(), .unavailable(reason:
                    "已选中的本地模型「\(displayName(forModelID: id))」文件缺失，请重新下载，或在「已下载模型」中重新启用。"
                ))
            }
            if let missing = firstMissingCriticalFile(at: path) {
                modelManager.disable(id)
                return (NoopEngine(), .unsupported(reason:
                    "本地模型「\(displayName(forModelID: id))」文件不完整（缺少 \(missing)）。" +
                    "请到「设置 → 已下载模型」删除该模型后重新下载。"
                ))
            }
            guard isMLXLinked else {
                return (NoopEngine(), .unsupported(reason:
                    Self.mlxUnavailableReason(modelName: displayName(forModelID: id))
                ))
            }
            let name = displayName(forModelID: id)
            return (GemmaMLXEngine(weightsPath: path), .active(name: name))
        }
    }

    /// 检查本地模型目录的 MLX 关键文件是否齐备：config.json / tokenizer.json（或同级）/ *.safetensors。
    /// 返回首个缺失的关键文件名（用于给出明确引导）；都齐全返回 nil。
    /// 此函数与 ModelManager.firstMissingCriticalFile 同语义，本处做镜像以减少耦合。
    private func firstMissingCriticalFile(at directoryPath: String) -> String? {
        let fm = FileManager.default
        let dir = URL(fileURLWithPath: directoryPath, isDirectory: true)
        if !fm.fileExists(atPath: dir.path) { return "权重目录" }
        if !fm.fileExists(atPath: dir.appendingPathComponent("config.json").path) {
            return "config.json"
        }
        let hasTokenizer = fm.fileExists(atPath: dir.appendingPathComponent("tokenizer.json").path)
            || fm.fileExists(atPath: dir.appendingPathComponent("tokenizer.model").path)
            || fm.fileExists(atPath: dir.appendingPathComponent("tokenizer_config.json").path)
        if !hasTokenizer { return "tokenizer.json" }
        let contents = (try? fm.contentsOfDirectory(atPath: dir.path)) ?? []
        if !contents.contains(where: { $0.hasSuffix(".safetensors") }) {
            return "*.safetensors"
        }
        return nil
    }

    /// 从 ModelManager 目录里查 id 对应的展示名；查不到则回退到「MLX 本地模型」。
    private func displayName(forModelID id: String) -> String {
        modelManager.catalog.first(where: { $0.id == id })?.displayName ?? "MLX 本地模型"
    }

    /// MLX 不可用时给用户的可操作原因（区分模拟器与未集成两种场景）。
    private static func mlxUnavailableReason(modelName: String) -> String {
        #if targetEnvironment(simulator)
        _ = modelName
        return "iOS 模拟器不支持 MLX 推理（Metal GPU 限制，MLX 后端在模拟器会崩溃）。" +
               "请连接 iPhone 真机，在真机上运行即可使用本地模型。"
        #else
        return "已启用「\(modelName)」，但当前构建未集成 MLX 推理内核，无法运行本地模型。" +
               "请在 Xcode 添加 mlx-swift-lm 与 huggingface/swift-transformers，并勾选 MLXLLM / MLXLMCommon / Tokenizers 三个框架。"
        #endif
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

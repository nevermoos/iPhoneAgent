// iPhoneAgent · Business Layer
// 对话编排（@MainActor）：send → 解析意图 → 分发工具（流式状态/结果）
// → 回填工具数据 → 本地模型生成 → 流式追加结论。

import Foundation
import Combine

@MainActor
final class ChatManager: ObservableObject {
    @Published var messages: [Message]
    @Published var isProcessing: Bool
    @Published var toolStatus: String?

    let session: AgentSession
    /// 注入的引擎（测试用）。生产环境每次对话动态解析 AppEnvironment.shared.currentEngine，
    /// 这样启用/切换模型后已有对话也能立即用上新引擎，无需重建 ChatManager。
    private let injectedEngine: LocalModelEngine?
    private let toolDispatcher: ToolDispatcher
    private let store: ConversationStore

    /// 当前轮次实际使用的引擎：优先动态解析，测试注入时用注入的。
    private var engine: LocalModelEngine {
        injectedEngine ?? AppEnvironment.shared.currentEngine
    }

    private var currentTask: Task<Void, Never>?

    private let systemPrompt = "你是完全运行在 iPhone 端侧的本地 AI Agent，所有推理都在设备本地完成，不会上传用户隐私。" +
        "你可以分析用户的本地数据，包括：健康（步数/心率/静息心率/活动能量）、运动与锻炼记录、" +
        "睡眠、地理位置（当前所在城市/坐标）、以及本地照片（场景分类与文字识别）。" +
        "当问题涉及上述本地数据时，前面工具已经把真实数据以 JSON 形式放在上下文里，" +
        "你必须严格基于这些真实数据给出简洁、友好、负责任的结论，绝不编造数据；" +
        "对于常规闲聊，你正常回答即可。"

    init(session: AgentSession, engine: LocalModelEngine? = nil,
         toolDispatcher: ToolDispatcher, store: ConversationStore) {
        self.session = session
        self.injectedEngine = engine
        self.toolDispatcher = toolDispatcher
        self.store = store
        self.messages = session.conversation.messages
        self.isProcessing = false
        self.toolStatus = nil
    }

    func load(_ conversation: Conversation) async {
        session.conversation = conversation
        messages = conversation.messages
    }

    func newSession() async {
        session.conversation = Conversation(title: "新对话", messages: [])
        messages = []
        toolStatus = nil
    }

    /// 发送用户消息：追加用户气泡后异步执行一轮对话。
    /// images：用户附带的图片（JPEG Data），用于多模态提问；纯文本模型会忽略。
    func send(_ text: String, images: [Data] = []) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isProcessing else { return }

        isProcessing = true
        toolStatus = nil
        append(Message(role: .user, text: trimmed, images: images))
        persist()

        currentTask = Task { await runTurn(userText: trimmed, images: images) }
    }

    /// 取消当前生成（停止按钮）。
    func cancel() {
        currentTask?.cancel()
        currentTask = nil
        isProcessing = false
        toolStatus = nil
        persist()
    }

    /// 重新生成：移除尾部助手/工具消息，用最后一条用户消息重跑。
    func regenerate() {
        guard !isProcessing else { return }
        var msgs = messages
        while let last = msgs.last, last.role == .assistant {
            msgs.removeLast()
        }
        guard let userText = msgs.last(where: { $0.role == .user })?.text,
              !userText.isEmpty else { return }
        messages = msgs
        isProcessing = true
        toolStatus = nil
        currentTask = Task { await runTurn(userText: userText) }
    }

    // MARK: - 一轮对话编排

    private func runTurn(userText: String, images: [Data] = []) async {
        defer {
            isProcessing = false
            toolStatus = nil
        }

        var intent = IntentParser().parse(userText)
        // 多模态场景：用户上传了图片、且文本命中「照片/截图」等关键词时，
        // 这是对**上传图片**的提问（应交给多模态模型直接看图），
        // 而不是查询系统相册；避免误触 Photo 工具把系统相册信息塞进上下文。
        if !images.isEmpty, case .findPhoto = intent {
            intent = .freeChat
        }
        var toolResults: [ToolResult] = []

        switch intent {
        case .freeChat:
            // 纯闲聊：不触发任何本地工具，直接交给本地模型生成。
            break
        default:
            do {
                for try await event in toolDispatcher.dispatch(intent) {
                    guard !Task.isCancelled else { return }
                    switch event {
                    case .status(let s):
                        toolStatus = s
                        ensureToolMessage(toolName: toolName(for: intent), status: .running, summary: nil)
                    case .result(let r):
                        toolResults.append(r)
                        updateToolMessage(toolName: r.toolName, status: .done, summary: r.summary)
                        toolStatus = nil
                    }
                }
            } catch {
                guard !Task.isCancelled else { return }
                toolStatus = nil
                append(Message(role: .assistant, text: "⚠️ 工具执行失败：\(error.localizedDescription)"))
                return
            }
        }

        guard !Task.isCancelled else { return }

        var modelMessages: [ModelMessage] = [
            ModelMessage(role: .system, content: systemPrompt),
            ModelMessage(role: .user, content: userText, images: images)
        ]
        for r in toolResults {
            modelMessages.append(ModelMessage(role: .tool, content: r.payload ?? r.summary, toolName: r.toolName))
        }

        let assistant = Message(role: .assistant, text: "")
        append(assistant)
        let idx = messages.count - 1

        do {
            // 每轮解析一次引擎引用，保证 isReady/load/generate 用同一个引擎实例。
            let activeEngine = engine
            // 保证引擎就绪（Mock 的 isReady 恒 true → load 不会被调用，无副作用）。
            // 用 try 而非 try?，让加载失败的真实原因能被 catch 捕获并展示给用户，
            // 而不是在后续 generate 时只看到"模型尚未就绪"。
            if !(await activeEngine.isReady()) {
                try await activeEngine.load()
            }
            // 思考模式开关：读取持久化的 thinkingEnabled（@AppStorage，默认 false）。
            // 无论开关如何，推理输出都不显示思考过程（GemmaMLXEngine 内 ThinkFilter 会
            // 过滤 `⚙Input`...`</thought>` 区块）；开关仅决定是否注入 `/no_think` 让模型
            // 尽量不生成 thinking。默认关闭 → 注入 `/no_think` 节省推理时间与显存。
            let thinkingEnabled = (UserDefaults.standard.object(forKey: "thinkingEnabled") as? Bool) ?? false
            for try await chunk in activeEngine.generate(messages: modelMessages,
                                                        config: ModelConfig(enableThinking: thinkingEnabled)) {
                guard !Task.isCancelled else { break }
                if case .text(let s) = chunk {
                    // 重新赋值整个数组以触发 @Published，保证流式实时刷新。
                    var copy = messages
                    copy[idx].text += s
                    messages = copy
                }
            }
        } catch {
            guard !Task.isCancelled else { return }
            // 把原始报错用更易懂的方式呈现给用户；尤其是 MLX 加载失败（config.json/tokenizer/权重）
            // 和 NoopEngine / engineUnavailable 时，给出可操作的引导文案。
            var copy = messages
            let hint = Self.actionableHint(for: error)
            let nsErr = error as NSError
            let baseDetail: String = {
                if let d = (error as? LocalizedError)?.errorDescription, !d.isEmpty { return d }
                let ns = (error as NSError).localizedDescription
                return ns.isEmpty ? "未知错误（\(nsErr.domain) #\(nsErr.code)）" : ns
            }()
            var line = "[生成失败：\(baseDetail)"
            if let hint {
                line += "\n\(hint)"
            }
            line += "]"
            copy[idx].text += "\n\(line)"
            messages = copy
        }

        // 用首条用户消息作为会话标题
        if session.conversation.title == "新对话",
           let first = messages.first(where: { $0.role == .user }) {
            session.conversation.title = String(first.text.prefix(20))
        }

        persist()
    }

    // MARK: - 内部辅助

    /// 针对常见错误给出可操作的下一步提示，避免用户被 "MLX 模型加载失败：config.json"
    /// 这类底层堆栈完全卡住。
    static func actionableHint(for error: Error) -> String? {
        let raw = (error as NSError).localizedDescription
            + " " + ((error as? LocalizedError)?.errorDescription ?? "")
        let lower = raw.lowercased()
        if lower.contains("config.json") || lower.contains("tokenizer")
            || lower.contains("safetensors") || lower.contains("weight") {
            return "提示：模型文件可能不完整或未被正确识别。请到「设置 → 已下载模型」中删除该模型后重新下载，并确保 Wi-Fi 稳定、不要中断。"
        }
        if lower.contains("notconfigured") || lower.contains("未配置") {
            return "提示：请到「设置 → 推理引擎」选择一个可用的引擎（Apple 端侧模型 或 已下载的本地模型）。"
        }
        if lower.contains("mlx") || lower.contains("未链接") || lower.contains("not linked") {
            return "提示：当前构建未集成 MLX 推理内核。请在 Xcode 添加 mlx-swift-lm 与 huggingface/swift-transformers 包，并勾选 MLXLLM / MLXLMCommon / Tokenizers 三个框架。"
        }
        if lower.contains("fileexists") || lower.contains("no such file") || lower.contains("模型缺失")
            || lower.contains("权重") || lower.contains("权重目录") {
            return "提示：找不到已下载的权重目录。请到「设置 → 已下载模型」确认模型文件完整，或删除后重新下载。"
        }
        if (error as? AgentError) != nil {
            return "提示：请到「设置 → 推理引擎」选择另一可用引擎，或重新启用本地模型。"
        }
        return nil
    }

    private func append(_ m: Message) {
        messages.append(m)
    }

    private func finishTurn() {
        session.conversation.messages = messages
        session.conversation.updatedAt = Date()
        isProcessing = false
        toolStatus = nil
        persist()
    }

    private func persist() {
        // 关键修复：先把手头最新的 @Published messages 写回 session.conversation，
        // 再持久化到磁盘。否则之前保存的会话 messages 始终停留在「加载时那份」，
        // 用户每次点进历史对话都会看到空对话（数据“丢失”）。
        session.conversation.messages = messages
        session.conversation.updatedAt = Date()
        do {
            try store.save(session.conversation)
        } catch {
            print("[ChatManager] 保存失败：\(error.localizedDescription)")
        }
    }

    private func toolName(for intent: AgentIntent) -> String {
        switch intent {
        case .analyzeHealth, .analyzeExercise, .analyzeSleep: return "health"
        case .findPhoto: return "photo"
        case .locate: return "location"
        case .freeChat: return "assistant"
        }
    }

    @discardableResult
    private func ensureToolMessage(toolName: String, status: ToolStatus, summary: String?) -> Int {
        if let idx = messages.firstIndex(where: {
            $0.toolCall?.toolName == toolName && $0.toolCall?.status != .done
        }) {
            return idx
        }
        let m = Message(role: .assistant, text: "",
                        toolCall: ToolCallInfo(toolName: toolName, status: status, summary: summary))
        append(m)
        return messages.count - 1
    }

    private func updateToolMessage(toolName: String, status: ToolStatus, summary: String?) {
        if let idx = messages.firstIndex(where: { $0.toolCall?.toolName == toolName }) {
            messages[idx].toolCall?.status = status
            messages[idx].toolCall?.summary = summary
        }
    }
}

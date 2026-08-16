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
    private let engine: LocalModelEngine
    private let toolDispatcher: ToolDispatcher
    private let store: ConversationStore

    private let systemPrompt = "你是完全运行在 iPhone 端侧的本地 AI Agent，所有推理都在设备本地完成，不会上传用户隐私。" +
        "你可以分析用户的本地数据，包括：健康（步数/心率/静息心率/活动能量）、运动与锻炼记录、" +
        "睡眠、地理位置（当前所在城市/坐标）、以及本地照片（场景分类与文字识别）。" +
        "当问题涉及上述本地数据时，前面工具已经把真实数据以 JSON 形式放在上下文里，" +
        "你必须严格基于这些真实数据给出简洁、友好、负责任的结论，绝不编造数据；" +
        "对于常规闲聊，你正常回答即可。"

    init(session: AgentSession, engine: LocalModelEngine,
         toolDispatcher: ToolDispatcher, store: ConversationStore) {
        self.session = session
        self.engine = engine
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

    func send(_ text: String) async {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isProcessing else { return }

        isProcessing = true
        toolStatus = nil

        append(Message(role: .user, text: trimmed))

        let intent = IntentParser().parse(trimmed)
        var toolResults: [ToolResult] = []

        switch intent {
        case .freeChat:
            // 纯闲聊：不触发任何本地工具，直接交给本地模型生成。
            break
        default:
            do {
                for try await event in toolDispatcher.dispatch(intent) {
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
                toolStatus = nil
                append(Message(role: .assistant, text: "⚠️ 工具执行失败：\(error.localizedDescription)"))
                finishTurn()
                return
            }
        }

        var modelMessages: [ModelMessage] = [
            ModelMessage(role: .system, content: systemPrompt),
            ModelMessage(role: .user, content: trimmed)
        ]
        for r in toolResults {
            modelMessages.append(ModelMessage(role: .tool, content: r.payload ?? r.summary, toolName: r.toolName))
        }

        let assistant = Message(role: .assistant, text: "")
        append(assistant)
        let idx = messages.count - 1

        do {
            // 保证引擎就绪（Mock 的 isReady 恒 true → load 不会被调用，无副作用）
            if !(await engine.isReady()) {
                try? await engine.load()
            }
            for try await chunk in engine.generate(messages: modelMessages, config: ModelConfig()) {
                if case .text(let s) = chunk {
                    messages[idx].text += s
                }
            }
        } catch {
            messages[idx].text += "\n[生成失败：\(error.localizedDescription)]"
        }

        // 用首条用户消息作为会话标题
        if session.conversation.title == "新对话",
           let first = messages.first(where: { $0.role == .user }) {
            session.conversation.title = String(first.text.prefix(20))
        }

        finishTurn()
    }

    // MARK: - 内部辅助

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

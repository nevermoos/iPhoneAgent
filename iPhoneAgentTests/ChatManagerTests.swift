// iPhoneAgentTests
// 编排层端到端单测：Mock 引擎 + Mock 服务，验证 send() 产出 user / tool / assistant 三类消息。
//
// ChatManager 为 @MainActor，因此测试方法与辅助方法统一标注 @MainActor，
// 直接调用 send() 并在方法顶层做断言（避免在大闭包内嵌套断言导致类型检查超时）。

import XCTest
@testable import iPhoneAgent

final class ChatManagerTests: XCTestCase {

    @MainActor
    func testSendHealthFlow() async {
        let messages = await buildAndSend("分析我今天的步数")

        // 1) 用户消息
        let hasUser = messages.contains(where: {
            $0.role == .user && $0.text == "分析我今天的步数"
        })
        XCTAssertTrue(hasUser, "应存在对应的用户消息")

        // 2) 工具中间态消息（健康）
        let toolMsg = messages.first(where: { $0.toolCall?.toolName == "health" })
        XCTAssertNotNil(toolMsg, "应存在健康工具消息")
        XCTAssertEqual(toolMsg?.toolCall?.status, .done)

        // 3) 助手结论（toolCall 为空）
        let assistant = messages.last(where: { $0.role == .assistant && $0.toolCall == nil })
        XCTAssertNotNil(assistant, "应存在助手结论消息")
        let hasSteps = assistant?.text.contains("步数") ?? false
        XCTAssertTrue(hasSteps, "结论应包含步数")
        let hasToday = assistant?.text.contains("今天") ?? false
        XCTAssertTrue(hasToday, "结论应包含日期标签")
    }

    @MainActor
    func testSendPhotoFlow() async {
        let messages = await buildAndSend("找今天的日落照片")

        let toolMsg = messages.first(where: { $0.toolCall?.toolName == "photo" })
        XCTAssertNotNil(toolMsg, "应存在照片工具消息")
        XCTAssertEqual(toolMsg?.toolCall?.status, .done)

        let assistant = messages.last(where: { $0.role == .assistant && $0.toolCall == nil })
        XCTAssertNotNil(assistant, "应存在助手结论消息")
        let hasSunset = assistant?.text.contains("日落") ?? false
        XCTAssertTrue(hasSunset, "结论应包含日落场景")
    }

    @MainActor
    func testSendFreeChat() async {
        let messages = await buildAndSend("你好")

        // 自由对话不应触发任何工具
        let hasTool = messages.contains(where: { $0.toolCall != nil })
        XCTAssertFalse(hasTool, "自由对话不应有工具消息")

        let assistant = messages.last(where: { $0.role == .assistant && $0.toolCall == nil })
        XCTAssertNotNil(assistant, "应存在助手回复")
        let replyEmpty = assistant?.text.isEmpty ?? true
        XCTAssertFalse(replyEmpty, "助手回复不应为空")
    }

    // MARK: - 内部辅助（@MainActor）

    @MainActor
    private func buildAndSend(_ text: String) async -> [Message] {
        let engine = MockModelEngine()
        let dispatcher = ToolDispatcher(
            health: MockHealthService(),
            photo: MockPhotoService(),
            vision: MockVisionService(),
            location: MockLocationService()
        )
        let store = ConversationStore(directory: tempDir())
        let session = AgentSession(conversation: Conversation(title: "新对话"))
        let cm = ChatManager(session: session, engine: engine,
                             toolDispatcher: dispatcher, store: store)
        // 新对话标题应在首条用户消息后更新
        XCTAssertEqual(session.conversation.title, "新对话")
        await cm.send(text)
        // send 为 fire-and-forget：等待一轮对话（工具流式状态 + 模型生成）结束。
        while cm.isProcessing {
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertNotEqual(session.conversation.title, "新对话", "标题应在首条消息后更新")
        return cm.messages
    }

    private func tempDir() -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("iPhoneAgentTests", isDirectory: true)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }
}

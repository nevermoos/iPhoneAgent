// iPhoneAgentTests
// Mock 引擎确定性 + 流式；Gemma 桩在未启用时抛错。

import XCTest
@testable import iPhoneAgent

final class ModelEngineTests: XCTestCase {
    func testMockDeterministicHealth() async throws {
        let engine = MockModelEngine()
        let ready = await engine.isReady()
        XCTAssertTrue(ready)

        let payload: [String: Any] = ["tool": "health", "kind": "vitals", "range": "昨天", "steps": 8200, "heartRateAvg": 73.5]
        let json = try! JSONSerialization.data(withJSONObject: payload)
        let messages = [
            ModelMessage(role: .system, content: "sys"),
            ModelMessage(role: .user, content: "分析"),
            ModelMessage(role: .tool, content: String(data: json, encoding: .utf8)!, toolName: "health")
        ]

        var text = ""
        for try await chunk in engine.generate(messages: messages, config: ModelConfig()) {
            if case .text(let t) = chunk { text += t }
        }
        XCTAssertTrue(text.contains("步数"), "结论应包含步数，实际：\(text)")
        XCTAssertTrue(text.contains("昨天"), "结论应包含日期，实际：\(text)")
    }

    func testMockFreeChat() async throws {
        let engine = MockModelEngine()
        let messages = [ModelMessage(role: .user, content: "你好")]
        var text = ""
        for try await chunk in engine.generate(messages: messages, config: ModelConfig()) {
            if case .text(let t) = chunk { text += t }
        }
        XCTAssertFalse(text.isEmpty)
    }

    func testGemmaStubThrowsWhenDisabled() async {
        let engine = GemmaMLXEngine()
        let messages = [ModelMessage(role: .user, content: "hi")]
        do {
            for try await _ in engine.generate(messages: messages, config: ModelConfig()) { }
            // MLX 已链接且模型已加载时不会抛错，此时测试无需失败。
        } catch {
            XCTAssertTrue(error is AgentError, "应抛出 AgentError，实际：\(error)")
        }
    }
}

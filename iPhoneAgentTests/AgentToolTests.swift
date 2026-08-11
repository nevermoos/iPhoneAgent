// iPhoneAgentTests
// 工具层单测：用内存 Mock 服务驱动 HealthTool / PhotoTool，验证事件流与 ToolResult。

import XCTest
@testable import iPhoneAgent

final class AgentToolTests: XCTestCase {

    func testHealthToolProducesStatusThenResult() async {
        let health = MockHealthService()
        health.stepsToReturn = 8200
        health.hrToReturn = [
            HeartRateSample(bpm: 72, date: Date()),
            HeartRateSample(bpm: 75, date: Date())
        ]
        let tool = HealthTool(health: health)
        let intent: AgentIntent = .analyzeHealth(metrics: [.steps, .heartRate], date: .yesterday)
        let input = ToolInput(intent: intent)

        var events: [ToolEvent] = []
        var result: ToolResult?
        do {
            for try await ev in tool.run(input: input) {
                events.append(ev)
                if case .result(let r) = ev { result = r }
            }
        } catch {
            XCTFail("HealthTool 不应抛错：\(error)")
        }

        // 事件流：先 status，后 result
        XCTAssertEqual(events.count, 2)
        if case .status(let s) = events[0] {
            XCTAssertEqual(s, "正在读取健康数据…")
        } else {
            XCTFail("首个事件应为 status")
        }

        XCTAssertNotNil(result)
        XCTAssertEqual(result?.toolName, "health")
        XCTAssertTrue(result?.summary.contains("步数") ?? false, "摘要应包含步数")
        XCTAssertTrue(result?.summary.contains("心率") ?? false, "摘要应包含心率")

        // payload 应为合法 JSON 且含结构化字段
        guard let payloadStr = result?.payload,
              let dict = (try? JSONSerialization.jsonObject(with: Data(payloadStr.utf8))) as? [String: Any] else {
            XCTFail("payload 非法 JSON"); return
        }
        XCTAssertEqual(dict["tool"] as? String, "health")
        XCTAssertEqual(dict["steps"] as? Double, 8200)
        if let hr = dict["heartRateAvg"] as? Double {
            XCTAssertEqual(hr, 73.5, accuracy: 0.01)
        } else {
            XCTFail("heartRateAvg 缺失或类型错误")
        }
        XCTAssertEqual(dict["sampleCount"] as? Int, 2)
    }

    func testPhotoToolAnalyzesScenes() async {
        let photo = MockPhotoService()
        let vision = MockVisionService()
        let tool = PhotoTool(photo: photo, vision: vision)
        let intent: AgentIntent = .findPhoto(date: .today, analyze: true)
        let input = ToolInput(intent: intent)

        var result: ToolResult?
        do {
            for try await ev in tool.run(input: input) {
                if case .result(let r) = ev { result = r }
            }
        } catch {
            XCTFail("PhotoTool 不应抛错：\(error)")
        }

        XCTAssertEqual(result?.toolName, "photo")
        XCTAssertTrue(result?.summary.contains("找到 1 张照片") ?? false, "摘要应包含照片数量")

        guard let payloadStr = result?.payload,
              let dict = (try? JSONSerialization.jsonObject(with: Data(payloadStr.utf8))) as? [String: Any] else {
            XCTFail("payload 非法 JSON"); return
        }
        XCTAssertEqual(dict["count"] as? Int, 1)
        let scenes = dict["scenes"] as? [[String: Any]] ?? []
        XCTAssertEqual(scenes.first?["label"] as? String, "sunset")
    }

    func testHealthToolRejectsNonHealthIntent() async {
        let tool = HealthTool(health: MockHealthService())
        let input = ToolInput(intent: .freeChat)
        do {
            for try await _ in tool.run(input: input) { }
            XCTFail("非健康意图应抛错")
        } catch {
            XCTAssertTrue(error is AgentError, "应抛出 AgentError，实际 \(error)")
        }
    }

    func testPhotoToolRejectsNonPhotoIntent() async {
        let tool = PhotoTool(photo: MockPhotoService(), vision: MockVisionService())
        let input = ToolInput(intent: .freeChat)
        do {
            for try await _ in tool.run(input: input) { }
            XCTFail("非照片意图应抛错")
        } catch {
            XCTAssertTrue(error is AgentError, "应抛出 AgentError，实际 \(error)")
        }
    }
}

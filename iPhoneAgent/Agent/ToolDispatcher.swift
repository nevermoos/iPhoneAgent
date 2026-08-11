// iPhoneAgent · Business Layer
// 工具协议、工具事件与分发器。

import Foundation

enum ToolEvent: Sendable {
    case status(String)   // 中间态：“正在读取健康数据…”
    case result(ToolResult)
}

struct ToolResult: Sendable {
    let toolName: String
    let summary: String
    /// 结构化数据（JSON 文本），回填进模型 prompt。
    let payload: String?

    init(toolName: String, summary: String, payload: String? = nil) {
        self.toolName = toolName
        self.summary = summary
        self.payload = payload
    }
}

struct ToolInput: Sendable {
    let intent: AgentIntent
}

protocol AgentTool: Sendable {
    var name: String { get }
    func run(input: ToolInput) -> AsyncThrowingStream<ToolEvent, Error>
}

final class ToolDispatcher: Sendable {
    private let health: HealthServicing
    private let photo: PhotoServicing
    private let vision: VisionServicing

    init(health: HealthServicing, photo: PhotoServicing, vision: VisionServicing) {
        self.health = health
        self.photo = photo
        self.vision = vision
    }

    func dispatch(_ intent: AgentIntent) -> AsyncThrowingStream<ToolEvent, Error> {
        switch intent {
        case .analyzeHealth:
            return HealthTool(health: health).run(input: ToolInput(intent: intent))
        case .findPhoto:
            return PhotoTool(photo: photo, vision: vision).run(input: ToolInput(intent: intent))
        case .freeChat:
            return AsyncThrowingStream { continuation in
                continuation.finish()  // 空流，不触发工具
            }
        }
    }
}

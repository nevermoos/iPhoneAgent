// iPhoneAgent · Agent Layer
// 工具分发器：把意图路由到对应工具（健康/照片/地理位置）。

import Foundation

enum ToolEvent {
    case status(String)
    case result(ToolResult)
}

protocol AgentTool {
    var name: String { get }
    func run(input: ToolInput) -> AsyncThrowingStream<ToolEvent, Error>
}

struct ToolInput {
    let intent: AgentIntent
}

struct ToolResult {
    let toolName: String
    let summary: String
    let payload: String?
}

/// 把 [String: Any] 序列化为 JSON 字符串，供本地模型消费。
func toolPayloadJSON(_ dict: [String: Any]) -> String? {
    guard JSONSerialization.isValidJSONObject(dict) else { return nil }
    guard let data = try? JSONSerialization.data(withJSONObject: dict, options: [.prettyPrinted]) else { return nil }
    return String(data: data, encoding: .utf8)
}

final class ToolDispatcher {
    private let health: HealthServicing
    private let photo: PhotoServicing
    private let vision: VisionServicing
    private let location: LocationServicing
    private lazy var healthTool = HealthTool(health: health)
    private lazy var photoTool = PhotoTool(photo: photo, vision: vision)
    private lazy var locationTool = LocationTool(location: location)

    init(health: HealthServicing, photo: PhotoServicing, vision: VisionServicing, location: LocationServicing) {
        self.health = health
        self.photo = photo
        self.vision = vision
        self.location = location
    }

    func dispatch(_ intent: AgentIntent) -> AsyncThrowingStream<ToolEvent, Error> {
        switch intent {
        case .analyzeHealth, .analyzeExercise, .analyzeSleep:
            return healthTool.run(input: ToolInput(intent: intent))
        case .findPhoto:
            return photoTool.run(input: ToolInput(intent: intent))
        case .locate:
            return locationTool.run(input: ToolInput(intent: intent))
        default:
            return AsyncThrowingStream { $0.finish(throwing: AgentError.invalidArgument("没有可用的工具处理该意图")) }
        }
    }
}

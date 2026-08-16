// iPhoneAgent · Agent Layer · Tools
// 地理位置工具：读取当前位置并逆地理编码，回填给本地模型回答“我在哪”等问题。

import Foundation

struct LocationTool: AgentTool {
    let name = "location"
    private let location: LocationServicing

    init(location: LocationServicing) {
        self.location = location
    }

    func run(input: ToolInput) -> AsyncThrowingStream<ToolEvent, Error> {
        AsyncThrowingStream { continuation in
            guard case .locate = input.intent else {
                continuation.finish(throwing: AgentError.invalidArgument("location 工具不支持该意图"))
                return
            }
            Task {
                do {
                    continuation.yield(.status("正在获取当前位置…"))
                    let snap = try await location.fetchCurrentPlace()
                    let summary = """
                    当前位置：\(snap.place)
                    坐标：\(String(format: "%.4f", snap.latitude)), \(String(format: "%.4f", snap.longitude))
                    授权状态：\(snap.authStatus)
                    """
                    let payload: [String: Any] = [
                        "place": snap.place,
                        "latitude": snap.latitude,
                        "longitude": snap.longitude,
                        "authStatus": snap.authStatus
                    ]
                    continuation.yield(.result(ToolResult(toolName: name, summary: summary, payload: toolPayloadJSON(payload))))
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
        }
    }
}

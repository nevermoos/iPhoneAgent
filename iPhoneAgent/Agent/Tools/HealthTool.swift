// iPhoneAgent · Business Layer · Tools
// 健康工具：解析意图 → 调 HealthService → 产出结构化 ToolResult。

import Foundation

final class HealthTool: AgentTool {
    let name = "health"
    private let health: HealthServicing

    init(health: HealthServicing) { self.health = health }

    func run(input: ToolInput) -> AsyncThrowingStream<ToolEvent, Error> {
        AsyncThrowingStream { continuation in
            Task {
                do {
                    continuation.yield(.status("正在读取健康数据…"))
                    guard case .analyzeHealth(let metrics, let dateSpec) = input.intent else {
                        throw AgentError.invalidArgument("HealthTool 收到非健康意图")
                    }
                    let interval = DateIntervalSpec.interval(for: dateSpec)
                    try await health.requestAuthorization()

                    var payload: [String: Any] = ["tool": "health"]
                    payload["date"] = DateIntervalSpec.label(for: dateSpec)
                    var summaryParts: [String] = []

                    if metrics.contains(.steps) {
                        let steps = try await health.fetchSteps(in: interval)
                        payload["steps"] = steps
                        summaryParts.append("步数 \(Int(steps)) 步")
                    }
                    if metrics.contains(.heartRate) {
                        let hr = try await health.fetchHeartRate(in: interval)
                        let avg = hr.isEmpty ? 0 : hr.map(\.bpm).reduce(0, +) / Double(hr.count)
                        payload["heartRateAvg"] = avg
                        payload["sampleCount"] = hr.count
                        summaryParts.append("平均心率 \(String(format: "%.1f", avg)) bpm")
                    }

                    let result = ToolResult(
                        toolName: "health",
                        summary: summaryParts.joined(separator: "，"),
                        payload: (try? JSONSerialization.data(withJSONObject: payload))
                            .flatMap { String(data: $0, encoding: .utf8) }
                    )
                    continuation.yield(.result(result))
                    continuation.finish()
                } catch {
                    continuation.yield(.status("健康数据读取失败"))
                    continuation.finish(throwing: AgentError.toolExecutionFailed(error.localizedDescription))
                }
            }
        }
    }
}

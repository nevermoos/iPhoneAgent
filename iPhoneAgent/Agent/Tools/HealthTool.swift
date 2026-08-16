// iPhoneAgent · Agent Layer · Tools
// 健康/运动/睡眠数据工具：读取本地 HealthKit 真实数据并回填给本地模型。

import Foundation

struct HealthTool: AgentTool {
    let name = "health"
    private let health: HealthServicing

    init(health: HealthServicing) {
        self.health = health
    }

    func run(input: ToolInput) -> AsyncThrowingStream<ToolEvent, Error> {
        AsyncThrowingStream { continuation in
            let intent = input.intent
            Task {
                do {
                    switch intent {
                    case .analyzeHealth(let metrics, let date):
                        try await runHealth(metrics: metrics, date: date, continuation: continuation)
                    case .analyzeExercise(let date):
                        try await runExercise(date: date, continuation: continuation)
                    case .analyzeSleep(let date):
                        try await runSleep(date: date, continuation: continuation)
                    default:
                        continuation.finish(throwing: AgentError.invalidArgument("health 工具不支持该意图"))
                        return
                    }
                } catch {
                    continuation.finish(throwing: error)
                }
            }
        }
    }

    private func runHealth(metrics: Set<HealthMetric>, date: DateSpec, continuation: AsyncThrowingStream<ToolEvent, Error>.Continuation) async throws {
        let interval = date.toInterval()
        continuation.yield(.status("正在读取健康数据（\(date.label)）…"))
        let intentMetrics = metrics.isEmpty ? [HealthMetric.steps, .heartRate, .activeEnergy] : metrics
        var parts: [String] = []
        var payload: [String: Any] = ["kind": "vitals", "range": date.label]

        if intentMetrics.contains(.steps) {
            let steps = try await health.fetchSteps(in: interval)
            parts.append("步数：\(Int(steps)) 步")
            payload["steps"] = Int(steps)
        }
        if intentMetrics.contains(.heartRate) {
            if let hr = try? await health.fetchHeartRate(in: interval), !hr.isEmpty {
                let avg = hr.map(\.bpm).reduce(0, +) / Double(hr.count)
                parts.append("平均心率：\(Int(avg)) bpm")
                payload["avgHeartRate"] = Int(avg)
            }
            if let resting = try? await health.fetchRestingHeartRate(in: interval) {
                parts.append("静息心率：\(Int(resting)) bpm")
                payload["restingHeartRate"] = Int(resting)
            }
        }
        if intentMetrics.contains(.activeEnergy) {
            let ae = try? await health.fetchActiveEnergy(in: interval)
            if let ae { parts.append("活动能量：\(Int(ae)) 千卡"); payload["activeEnergyKcal"] = Int(ae) }
        }

        let summary = parts.isEmpty ? "（\(date.label) 暂无健康数据）" : parts.joined(separator: "；")
        continuation.yield(.result(ToolResult(toolName: name, summary: summary, payload: toolPayloadJSON(payload))))
        continuation.finish()
    }

    private func runExercise(date: DateSpec, continuation: AsyncThrowingStream<ToolEvent, Error>.Continuation) async throws {
        let interval = date.toInterval()
        continuation.yield(.status("正在读取锻炼记录（\(date.label)）…"))
        let workouts = try await health.fetchWorkouts(in: interval)
        var payload: [String: Any] = ["kind": "exercise", "range": date.label, "count": workouts.count]
        guard !workouts.isEmpty else {
            let summary = "（\(date.label) 没有锻炼记录）"
            continuation.yield(.result(ToolResult(toolName: name, summary: summary, payload: toolPayloadJSON(payload))))
            continuation.finish()
            return
        }
        let lines = workouts.prefix(10).enumerated().map { i, w in
            var s = "\(i + 1). \(w.activity) \(String(format: "%.0f", w.durationMin)) 分钟"
            if let d = w.distanceKm { s += "，距离 \(String(format: "%.1f", d)) km" }
            if let e = w.energyKcal { s += "，消耗 \(String(format: "%.0f", e)) 千卡" }
            return s
        }
        let summary = "\(date.label) 共 \(workouts.count) 次锻炼：\n" + lines.joined(separator: "\n")
        payload["items"] = workouts.prefix(10).map {
            ["activity": $0.activity, "durationMin": $0.durationMin,
             "distanceKm": $0.distanceKm ?? 0, "energyKcal": $0.energyKcal ?? 0]
        }
        continuation.yield(.result(ToolResult(toolName: name, summary: summary, payload: toolPayloadJSON(payload))))
        continuation.finish()
    }

    private func runSleep(date: DateSpec, continuation: AsyncThrowingStream<ToolEvent, Error>.Continuation) async throws {
        let interval = date.toInterval()
        continuation.yield(.status("正在读取睡眠数据（\(date.label)）…"))
        let sleep = try await health.fetchSleep(in: interval)
        var payload: [String: Any] = ["kind": "sleep", "range": date.label]
        let summary: String
        if let s = sleep {
            let f = DateFormatter()
            f.dateFormat = "HH:mm"
            let bed = s.bedtime.map { f.string(from: $0) } ?? "—"
            let wake = s.wakeTime.map { f.string(from: $0) } ?? "—"
            summary = "\(date.label) 睡眠共 \(String(format: "%.1f", s.totalHours)) 小时，入睡约 \(bed)，醒来约 \(wake)"
            payload["totalHours"] = s.totalHours
            payload["bedtime"] = s.bedtime?.timeIntervalSince1970
            payload["wakeTime"] = s.wakeTime?.timeIntervalSince1970
        } else {
            summary = "（\(date.label) 没有睡眠数据）"
        }
        continuation.yield(.result(ToolResult(toolName: name, summary: summary, payload: toolPayloadJSON(payload))))
        continuation.finish()
    }
}

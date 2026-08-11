// iPhoneAgent · Business Layer
// 意图模型与日期规约。

import Foundation

enum HealthMetric: String, Codable, Sendable {
    case steps
    case heartRate
}

/// 日期规约：相对日期或具体日期。
enum DateSpec: Sendable, Equatable {
    case today
    case yesterday
    case thisWeek
    case specific(Date)
}

/// 解析后的高层意图。
enum AgentIntent: Sendable, Equatable {
    case analyzeHealth(metrics: Set<HealthMetric>, date: DateSpec)
    case findPhoto(date: DateSpec, analyze: Bool)
    case freeChat
}

/// DateSpec 与 DateInterval / Date / 文案标签 的转换工具。
enum DateIntervalSpec {
    static func interval(for spec: DateSpec) -> DateInterval {
        let cal = Calendar.current
        let now = Date()
        switch spec {
        case .today:
            let start = cal.startOfDay(for: now)
            let end = cal.date(byAdding: .day, value: 1, to: start) ?? now
            return DateInterval(start: start, end: end)
        case .yesterday:
            let start = cal.date(byAdding: .day, value: -1, to: cal.startOfDay(for: now)) ?? now
            let end = cal.startOfDay(for: now)
            return DateInterval(start: start, end: end)
        case .thisWeek:
            let start = cal.date(from: cal.dateComponents([.yearForWeekOfYear, .weekOfYear], from: now)) ?? now
            let end = cal.date(byAdding: .day, value: 7, to: start) ?? now
            return DateInterval(start: start, end: end)
        case .specific(let d):
            let start = cal.startOfDay(for: d)
            let end = cal.date(byAdding: .day, value: 1, to: start) ?? d
            return DateInterval(start: start, end: end)
        }
    }

    static func date(for spec: DateSpec) -> Date {
        switch spec {
        case .today: return Date()
        case .yesterday: return Calendar.current.date(byAdding: .day, value: -1, to: Date()) ?? Date()
        case .thisWeek: return Date()
        case .specific(let d): return d
        }
    }

    static func label(for spec: DateSpec) -> String {
        let fmt = DateFormatter()
        fmt.dateStyle = .medium
        fmt.locale = Locale(identifier: "zh_CN")
        switch spec {
        case .today: return "今天"
        case .yesterday: return "昨天"
        case .thisWeek: return "本周"
        case .specific(let d): return fmt.string(from: d)
        }
    }
}

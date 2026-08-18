// iPhoneAgent · Agent Layer
// 意图模型：描述本地 Agent 要做什么（健康/运动/睡眠/位置/照片/闲聊）。

import Foundation

/// 健康指标维度。
enum HealthMetric: String, Sendable, Codable, CaseIterable {
    case steps
    case heartRate
    case activeEnergy
}

/// 用户意图。
enum AgentIntent: Sendable, Codable, Equatable {
    case analyzeHealth(metrics: Set<HealthMetric>, date: DateSpec)
    case analyzeExercise(date: DateSpec)
    case analyzeSleep(date: DateSpec)
    case locate
    case findPhoto(date: DateSpec, analyze: Bool)
    case freeChat

    /// 用于日志/展示的简短标签。
    var label: String {
        switch self {
        case .analyzeHealth: return "健康数据分析"
        case .analyzeExercise: return "运动/锻炼分析"
        case .analyzeSleep: return "睡眠分析"
        case .locate: return "地理位置"
        case .findPhoto: return "照片检索"
        case .freeChat: return "闲聊"
        }
    }
}

/// 时间范围描述。
enum DateSpec: String, Sendable, Codable, CaseIterable {
    case today
    case yesterday
    case thisWeek
    case recent7 = "recent7"
    case recent30 = "recent30"

    var label: String {
        switch self {
        case .today: return "今天"
        case .yesterday: return "昨天"
        case .thisWeek: return "本周"
        case .recent7: return "最近 7 天"
        case .recent30: return "最近 30 天"
        }
    }

    /// 转为真实查询区间（结束时间=现在）。
    func toInterval() -> DateInterval {
        let cal = Calendar.current
        let end = Date()
        let start: Date
        switch self {
        case .today:
            start = cal.startOfDay(for: end)
        case .yesterday:
            let d = cal.date(byAdding: .day, value: -1, to: cal.startOfDay(for: end)) ?? end
            start = d
            return DateInterval(start: d, end: cal.date(byAdding: .day, value: 1, to: d) ?? end)
        case .thisWeek:
            let weekday = cal.component(.weekday, from: end)
            let daysFromSunday = (weekday + 6) % 7
            start = cal.date(byAdding: .day, value: -daysFromSunday, to: cal.startOfDay(for: end)) ?? end
        case .recent7:
            start = cal.date(byAdding: .day, value: -6, to: cal.startOfDay(for: end)) ?? end
        case .recent30:
            start = cal.date(byAdding: .day, value: -29, to: cal.startOfDay(for: end)) ?? end
        }
        return DateInterval(start: start, end: end)
    }
}

// iPhoneAgent · Business Layer
// 规则式意图解析（确定性、可单测）。

import Foundation

struct IntentParser {
    func parse(_ text: String) -> AgentIntent {
        let t = text

        let hasPhoto = containsAny(t, ["照片", "图片", "拍照", "相册", "相片", "日落", "风景", "截图", "相簿"])
        let hasSteps = containsAny(t, ["步数", "走路", "步行", "步", "运动", "活动"])
        let hasHR = containsAny(t, ["心率", "心跳", "心拍", "脉搏"])
        let hasHealth = hasSteps || hasHR || containsAny(t, ["健康", "身体", "睡眠"])

        let date = extractDate(t) ?? .today

        if hasPhoto {
            return .findPhoto(date: date, analyze: true)
        }
        if hasHealth {
            var metrics: Set<HealthMetric> = []
            if hasSteps { metrics.insert(.steps) }
            if hasHR { metrics.insert(.heartRate) }
            if metrics.isEmpty { metrics = [.steps, .heartRate] }
            return .analyzeHealth(metrics: metrics, date: date)
        }
        return .freeChat
    }

    // MARK: - 私有

    private func containsAny(_ s: String, _ keys: [String]) -> Bool {
        keys.contains { s.contains($0) }
    }

    private func extractDate(_ s: String) -> DateSpec? {
        if containsAny(s, ["今天", "今日", "现在"]) { return .today }
        if containsAny(s, ["昨天", "昨日"]) { return .yesterday }
        if containsAny(s, ["本周", "这周", "这一周", "最近一周"]) { return .thisWeek }

        let cal = Calendar.current
        // yyyy-MM-dd 或 yyyy/MM/dd
        if let d = match(pattern: #"(\d{4})[-/](\d{1,2})[-/](\d{1,2})"#, s, cal, .year) { return .specific(d) }
        // M月D日 / M月D号
        if let d = matchCN(s, cal) { return .specific(d) }
        // M/D
        if let d = match(pattern: #"(\d{1,2})/(\d{1,2})"#, s, cal, .month) { return .specific(d) }

        return nil
    }

    private func match(pattern: String, _ s: String, _ cal: Calendar, _ field: Calendar.Component) -> Date? {
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let m = regex.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) else { return nil }
        let groups = (1...regex.numberOfCaptureGroups).compactMap { i -> Int? in
            guard let r = Range(m.range(at: i), in: s) else { return nil }
            return Int(s[r])
        }
        guard groups.count >= 2 else { return nil }
        var dc = DateComponents()
        if field == .year, groups.count >= 3 {
            dc.year = groups[0]; dc.month = groups[1]; dc.day = groups[2]
        } else {
            dc.month = groups[0]; dc.day = groups[1]
        }
        dc.hour = 12
        return cal.date(from: dc)
    }

    private func matchCN(_ s: String, _ cal: Calendar) -> Date? {
        let pattern = #"(\d{1,2})月(\d{1,2})[日号]"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let m = regex.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)),
              let rm = Range(m.range(at: 1), in: s), let month = Int(s[rm]),
              let rd = Range(m.range(at: 2), in: s), let day = Int(s[rd]) else { return nil }
        var dc = DateComponents(); dc.month = month; dc.day = day; dc.hour = 12
        return cal.date(from: dc)
    }
}

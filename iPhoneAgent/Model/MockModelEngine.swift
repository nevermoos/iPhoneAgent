// iPhoneAgent · Model Layer
// 仅供单元测试使用的确定性回退引擎：依据工具回填的数据生成自然语言结论，逐词流式返回。
// 注意：它不再是 App 运行时可选的「演示引擎」——App 运行时只运行真实端侧推理
// （Apple 端侧 / 已下载的本地模型），未配置时由 AppEnvironment 解析为「不可用」。

import Foundation

struct MockModelEngine: LocalModelEngine {
    let id = "mock"
    let displayName = "Mock（测试用回退引擎）"

    func isReady() async -> Bool { true }

    func load() async throws {
        // 离线引擎无需加载权重。
    }

    func generate(messages: [ModelMessage], config: ModelConfig) -> AsyncThrowingStream<ModelChunk, Error> {
        AsyncThrowingStream { continuation in
            Task {
                let conclusion = Self.conclusion(from: messages)
                // 按空格切词流式返回（保留标点符号）。
                let tokens = conclusion.components(separatedBy: " ").map { $0 + " " }
                for t in tokens {
                    continuation.yield(.text(t))
                }
                continuation.yield(.done)
                continuation.finish()
            }
        }
    }

    // MARK: - 结论生成（确定性）

    static func conclusion(from messages: [ModelMessage]) -> String {
        if let tool = messages.last(where: { $0.role == .tool }) {
            switch tool.toolName {
            case "health":   return healthConclusion(tool.content)
            case "photo":    return photoConclusion(tool.content)
            case "location": return locationConclusion(tool.content)
            default:
                return "我获取到了工具返回的数据：\(String(tool.content.prefix(80)))… 结合这些信息，我为你做了简要分析，完整结论请在 App 中查看。"
            }
        }
        return "你好，我是你的 iPhone 端侧 AI 助手。你可以让我分析本地数据，" +
               "例如“我最近运动了多少”“昨晚睡了多久”“我在哪”“找找最近拍的照片并分析内容”。" +
               "所有分析都在设备本地完成，不会上传你的隐私。"
    }

    // MARK: - 各意图结论

    static func healthConclusion(_ content: String) -> String {
        guard let dict = parseJSON(content) else {
            return "我已读取你的健康数据（\(content.prefix(60))）。请确认健康权限已开启后重试。"
        }
        let range = dict["range"] as? String ?? "该时间段"
        switch dict["kind"] as? String {
        case "vitals":
            let steps = dict["steps"] as? Int
            let hr = dict["avgHeartRate"] as? Int
            let resting = dict["restingHeartRate"] as? Int
            let ae = dict["activeEnergyKcal"] as? Int
            var parts: [String] = []
            if let s = steps { parts.append("步数约 \(s) 步") }
            if let h = hr { parts.append("平均心率约 \(h) bpm") }
            if let r = resting { parts.append("静息心率约 \(r) bpm") }
            if let e = ae { parts.append("活动能量约 \(e) 千卡") }
            let detail = parts.isEmpty ? "暂无数据" : parts.joined(separator: "，")
            let activity = (steps ?? 0) > 8000 ? "较好" : "适中"
            let heart = (hr ?? 0) > 90 ? "偏高水平" : "正常范围"
            return "根据 \(range) 的健康数据（\(detail)）：活动水平\(activity)，心率处于\(heart)。" +
                   "建议保持规律运动与作息，如有不适请咨询医生。以上为本地模型基于真实数据的分析。"
        case "exercise":
            let count = dict["count"] as? Int ?? 0
            guard count > 0, let items = dict["items"] as? [[String: Any]] else {
                return "\(range) 没有锻炼记录，建议安排一些运动，比如快走、跑步或骑行。"
            }
            let top = items.prefix(3).map {
                "\($0["activity"] as? String ?? "运动") \(String(format: "%.0f", $0["durationMin"] as? Double ?? 0)) 分钟"
            }.joined(separator: "、")
            return "\(range) 你共进行了 \(count) 次锻炼，例如：\(top)。继续保持，运动有助于提升心肺功能与睡眠质量。"
        case "sleep":
            guard let hours = dict["totalHours"] as? Double else { return "\(range) 暂无睡眠数据。" }
            let f = DateFormatter(); f.dateFormat = "HH:mm"
            let bed = (dict["bedtime"] as? TimeInterval).flatMap { Date(timeIntervalSince1970: $0) }.map { f.string(from: $0) } ?? "—"
            let wake = (dict["wakeTime"] as? TimeInterval).flatMap { Date(timeIntervalSince1970: $0) }.map { f.string(from: $0) } ?? "—"
            let quality = hours >= 7 ? "充足" : (hours >= 6 ? "基本足够" : "偏少")
            return "\(range) 你的睡眠约 \(String(format: "%.1f", hours)) 小时（入睡约 \(bed)，醒来约 \(wake)），时长\(quality)。" +
                   "建议规律作息、睡前少看屏幕以提升睡眠质量。"
        default:
            return "我已读取 \(range) 的健康数据，但暂无法细分类型。\(content.prefix(40))"
        }
    }

    static func photoConclusion(_ content: String) -> String {
        guard let dict = parseJSON(content) else {
            return "我已检索到你的照片（\(content.prefix(60))），但无法解析为结构化结果。"
        }
        let count = dict["count"] as? Int ?? 0
        let findings = dict["findings"] as? [String] ?? []
        let top = findings.prefix(3).joined(separator: "；")
        let sceneText = findings.joined(separator: " ").lowercased()
        let isSunset = sceneText.contains("sunset") || sceneText.contains("日落")
        var text = "我在该范围找到 \(count) 张照片。"
        if !findings.isEmpty { text += "前几张内容：\(top)。" }
        text += "从端侧视觉识别看，这很可能是一组\(isSunset ? "日落 / 黄昏" : "日常")影像。本地模型已完成场景分析。"
        return text
    }

    static func locationConclusion(_ content: String) -> String {
        guard let dict = parseJSON(content), let place = dict["place"] as? String else {
            return "我已获取你的位置信息（\(content.prefix(60))）。"
        }
        let lat = dict["latitude"] as? Double
        let lon = dict["longitude"] as? Double
        let coord = (lat != nil && lon != nil) ? String(format: "（坐标 %.3f, %.3f）", lat!, lon!) : ""
        return "你当前位于：\(place)\(coord)。本地模型可基于你的地理位置回答相关问题，例如周边环境、通勤距离等。"
    }

    private static func parseJSON(_ content: String) -> [String: Any]? {
        guard let data = content.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data, options: []),
              let dict = obj as? [String: Any] else { return nil }
        return dict
    }
}

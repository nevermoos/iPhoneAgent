// iPhoneAgent · Agent Layer
// 基于关键词把用户自然语言映射到 AgentIntent（本地端侧意图解析）。

import Foundation

struct IntentRule {
    let intent: AgentIntent
    let keywords: [String]
}

struct IntentParser {
    /// 规则按匹配优先级排列：越靠前越优先。
    static let rules: [IntentRule] = [
        // 地理位置
        IntentRule(intent: .locate, keywords: [
            "我在哪", "我在哪里", "我的位置", "当前位置", "现在在哪", "地理位置",
            "坐标", "经纬度", "定位", "所在城市", "当前城市", "我现在"
        ]),
        // 照片
        IntentRule(intent: .findPhoto(date: .recent30, analyze: true), keywords: [
            "照片", "相册", "图库", "截图", "相片", "photo", "照片里", "图里"
        ]),
        // 运动 / 锻炼
        IntentRule(intent: .analyzeExercise(date: .recent7), keywords: [
            "运动", "锻炼", "健身", "跑步", "骑行", "徒步", "游泳", "瑜伽",
            "workout", "训练", "锻炼记录", "运动记录", "健身记录"
        ]),
        // 睡眠
        IntentRule(intent: .analyzeSleep(date: .recent7), keywords: [
            "睡眠", "睡觉", "几点睡", "睡了多久", "作息", "睡眠记录", "sleep"
        ]),
        // 健康（步数/心率/活动能量等）
        IntentRule(intent: .analyzeHealth(metrics: [.steps, .heartRate, .activeEnergy], date: .recent7), keywords: [
            "健康", "步数", "心率", "心跳", "活动能量", "卡路里", "千卡", "身体", "健康数据"
        ])
    ]

    /// 解析用户消息为意图。命中优先级最高的规则；无命中则为闲聊。
    func parse(_ text: String) -> AgentIntent {
        let t = text.lowercased()
        for rule in Self.rules {
            if rule.keywords.contains(where: { t.contains($0.lowercased()) }) {
                return refine(rule.intent, text: text)
            }
        }
        return .freeChat
    }

    /// 根据原文进一步细化时间范围与参数。
    private func refine(_ intent: AgentIntent, text: String) -> AgentIntent {
        let t = text.lowercased()
        let spec: DateSpec = t.contains("今天") ? .today : (t.contains("本周") || t.contains("这周") ? .thisWeek : (t.contains("30") || t.contains("一个月") ? .recent30 : .recent7))
        switch intent {
        case .analyzeExercise:
            return .analyzeExercise(date: spec)
        case .analyzeSleep:
            return .analyzeSleep(date: spec)
        case .analyzeHealth(let metrics, _):
            var m = metrics
            if t.contains("步数") { m.insert(.steps) }
            if t.contains("心率") || t.contains("心跳") { m.insert(.heartRate) }
            if t.contains("能量") || t.contains("卡路里") || t.contains("千卡") { m.insert(.activeEnergy) }
            if m.isEmpty { m = [.steps, .heartRate, .activeEnergy] }
            return .analyzeHealth(metrics: m, date: spec)
        case .findPhoto:
            let analyze = !(t.contains("不分析") || t.contains("只找"))
            let pspec: DateSpec = t.contains("今天") ? .today : (t.contains("本周") ? .thisWeek : .recent30)
            return .findPhoto(date: pspec, analyze: analyze)
        default:
            return intent
        }
    }
}

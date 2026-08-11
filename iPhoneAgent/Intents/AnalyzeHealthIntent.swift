// iPhoneAgent · Intents Layer
// Siri / 快捷指令：分析某天的健康数据。

import AppIntents
import Foundation

struct AnalyzeHealthIntent: AppIntent {
    static var openAppWhenRun = true
    static var title: LocalizedStringResource = "分析健康"
    static var description = IntentDescription("分析某天的步数或心率等健康数据。")

    @Parameter(title: "日期", description: "如 昨天、今天、6月1日", default: "今天")
    var date: String?

    @Parameter(title: "指标", description: "步数 / 心率 / 健康", default: "健康")
    var metric: String?

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let d = date ?? "今天"
        let m = metric ?? "健康"
        let prompt = "分析我\(d)的\(m)"
        let dialog = await AgentIntentHelpers.route(prompt)
        return .result(dialog: IntentDialog(stringLiteral: dialog))
    }
}

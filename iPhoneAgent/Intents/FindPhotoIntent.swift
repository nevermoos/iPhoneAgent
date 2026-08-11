// iPhoneAgent · Intents Layer
// Siri / 快捷指令：查找并分析某天的照片。

import AppIntents
import Foundation

struct FindPhotoIntent: AppIntent {
    static var openAppWhenRun = true
    static var title: LocalizedStringResource = "查找照片"
    static var description = IntentDescription("查找并分析某天的照片。")

    @Parameter(title: "日期", description: "如 6月1日、昨天", default: "今天")
    var date: String?

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let d = date ?? "今天"
        let prompt = "找\(d)的照片并分析"
        let dialog = await AgentIntentHelpers.route(prompt)
        return .result(dialog: IntentDialog(stringLiteral: dialog))
    }
}

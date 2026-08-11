// iPhoneAgent · Intents Layer
// “Hey Siri，问 iPhoneAgent …” 入口。打开 App 并路由到 ChatManager。

import AppIntents
import Foundation

struct AskAgentIntent: AppIntent {
    static var openAppWhenRun = true
    static var title: LocalizedStringResource = "问 Agent"
    static var description = IntentDescription("向 iPhone Agent 提问，自动分析健康或照片。")

    @Parameter(title: "问题")
    var prompt: String

    static var parameterSummary: some ParameterSummary {
        Summary("向 iPhone Agent 提问") {
            \.$prompt
        }
    }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let dialog = await AgentIntentHelpers.route(prompt)
        return .result(dialog: IntentDialog(stringLiteral: dialog))
    }
}

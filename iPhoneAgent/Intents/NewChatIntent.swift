// iPhoneAgent · Intents Layer
// Siri / 快捷指令：新建对话。

import AppIntents
import Foundation

struct NewChatIntent: AppIntent {
    static var openAppWhenRun = true
    static var title: LocalizedStringResource = "新建对话"
    static var description = IntentDescription("在 iPhone Agent 中新建一个对话。")

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let dialog = await AgentIntentHelpers.newChat()
        return .result(dialog: IntentDialog(stringLiteral: dialog))
    }
}

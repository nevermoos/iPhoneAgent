// iPhoneAgent · Intents Layer
// 桥接 AppIntents ↔ ChatManager：取/建会话并发送，返回给 Siri 的对话文案。

import Foundation
import AppIntents

@MainActor
enum AgentIntentHelpers {
    /// 新建会话并发送一条消息，返回确认文案。
    static func route(_ prompt: String) async -> String {
        let cm = AppEnvironment.shared.managerForNew()
        await cm.send(prompt)
        return "已为你分析，请在 App 中查看结果。"
    }

    /// 新建一个空白对话。
    static func newChat() async -> String {
        _ = AppEnvironment.shared.managerForNew()
        return "已创建新对话。"
    }
}

// iPhoneAgent · Intents Layer
// 注册 Siri / 快捷指令短语（iOS 17 AppShortcutsProvider）。

import AppIntents
import Foundation

@available(iOS 17.0, *)
final class AgentShortcutsProvider: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: AskAgentIntent(),
            phrases: [
                "问 \(.applicationName) 问题",
                "让 \(.applicationName) 分析"
            ],
            shortTitle: "问 Agent",
            systemImageName: "bubble.left.and.bubble.right"
        )
        AppShortcut(
            intent: NewChatIntent(),
            phrases: ["在 \(.applicationName) 新建对话"],
            shortTitle: "新建对话",
            systemImageName: "square.and.pencil"
        )
    }
}

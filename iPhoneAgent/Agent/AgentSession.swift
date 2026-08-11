// iPhoneAgent · Business Layer
// 活动会话封装：持有对话与对应的 ChatManager（弱引用以避免循环）。

import Foundation

final class AgentSession {
    var conversation: Conversation
    weak var chatManager: ChatManager?

    init(conversation: Conversation, chatManager: ChatManager? = nil) {
        self.conversation = conversation
        self.chatManager = chatManager
    }
}

// iPhoneAgent · UI Layer · Components
// 消息气泡：用户右、助手左，圆角卡片。

import SwiftUI

struct MessageBubble: View {
    let message: Message

    var body: some View {
        HStack {
            if message.role == .user { Spacer(minLength: 0) }
            Text(message.text.isEmpty ? "…" : message.text)
                .font(Theme.fontBody)
                .foregroundStyle(message.role == .user ? Theme.textOnUserBubble : Theme.textPrimary)
                .padding(10)
                .background(
                    message.role == .user ? Theme.bubbleUser : Theme.bubbleAssistant,
                    in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
                )
                .frame(
                    maxWidth: UIScreen.main.bounds.width * Theme.maxBubbleWidthRatio,
                    alignment: message.role == .user ? .trailing : .leading
                )
            if message.role == .assistant { Spacer(minLength: 0) }
        }
    }
}

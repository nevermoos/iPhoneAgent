// iPhoneAgent · UI Layer
// 消息气泡：用户气泡用强调渐变 + 白字；助手气泡为设计稿浅色卡片（圆角 18 + 发丝边框）。
// 支持流式打字点与「复制」微操作。

import SwiftUI

struct MessageBubble: View {
    let message: Message
    var isStreaming: Bool = false

    private var maxWidth: CGFloat {
        UIScreen.main.bounds.width * Theme.maxBubbleWidthRatio
    }

    @ViewBuilder var body: some View {
        switch message.role {
        case .user:
            HStack { Spacer(); bubbleContentUser }
        case .assistant, .system, .tool:
            HStack { bubbleContentAssistant; Spacer() }
        }
    }

    private var bubbleContentUser: some View {
        VStack(alignment: .trailing, spacing: 4) {
            if !message.text.isEmpty {
                Text(message.text)
                    .font(Theme.fontBody)
                    .foregroundStyle(Theme.textOnUserBubble)
                    .padding(14)
                    .background(
                        Theme.accentGradient,
                        in: RoundedRectangle(cornerRadius: Theme.radiusBubble, style: .continuous)
                    )
            }
            if isStreaming {
                HStack(spacing: 4) {
                    ForEach(0..<3, id: \.self) { i in
                        Circle()
                            .fill(Theme.textTertiary)
                            .frame(width: 6, height: 6)
                            .opacity(0.4 + 0.2 * Double(i))
                    }
                }
                .padding(.trailing, 6)
                .padding(.bottom, 2)
            }
        }
        .frame(maxWidth: maxWidth, alignment: .trailing)
    }

    private var bubbleContentAssistant: some View {
        VStack(alignment: .leading, spacing: 4) {
            if !message.text.isEmpty {
                MarkdownText(message.text, font: Theme.fontBody, textColor: Theme.textPrimary)
                    .padding(14)
                    .background(
                        Theme.bubbleAssistant,
                        in: RoundedRectangle(cornerRadius: Theme.radiusBubble, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: Theme.radiusBubble, style: .continuous)
                            .stroke(Theme.hairline, lineWidth: 0.8)
                    )
            }

            if !message.text.isEmpty && !isStreaming {
                HStack(spacing: 16) {
                    Button {
                        UIPasteboard.general.string = message.text
                    } label: {
                        Image(systemName: "doc.on.doc")
                            .font(.system(size: 15))
                            .foregroundStyle(Theme.accent)
                    }
                }
                .padding(.leading, 6)
                .padding(.top, 2)
            }
        }
        .frame(maxWidth: maxWidth, alignment: .leading)
    }
}

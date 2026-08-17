// iPhoneAgent · UI Layer
// 消息气泡：用户右、助手左；助手支持 Markdown 与流式光标。
// 工具类消息由 ChatView 直接交给 ToolCallView 渲染。

import SwiftUI

struct MessageBubble: View {
    let message: Message
    var isStreaming: Bool = false

    private var maxWidth: CGFloat {
        UIScreen.main.bounds.width * Theme.maxBubbleWidthRatio
    }

    var body: some View {
        HStack {
            if message.role == .user {
                Spacer(minLength: 0)
                Text(message.text.isEmpty ? "…" : message.text)
                    .font(Theme.fontBody)
                    .foregroundStyle(Theme.textOnUserBubble)
                    .padding(12)
                    .background(
                        Theme.accentGradient,
                        in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
                    )
                    .frame(maxWidth: maxWidth, alignment: .trailing)
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    if message.text.isEmpty && isStreaming {
                        TypingIndicator()
                    } else {
                        HStack(alignment: .bottom, spacing: 3) {
                            MarkdownText(message.text, font: Theme.fontBody, textColor: Theme.textPrimary)
                            if isStreaming { StreamingCursor() }
                        }
                    }
                }
                .padding(12)
                .background(
                    Theme.bubbleAssistant,
                    in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
                        .stroke(Theme.hairline, lineWidth: 0.8)
                )
                .frame(maxWidth: maxWidth, alignment: .leading)
                Spacer(minLength: 0)
            }
        }
    }
}

/// 打字指示器：三个跳动的小圆点（reduce-motion 下静止低饱和小点）。
struct TypingIndicator: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var phase = 0
    private let timer = Timer.publish(every: 0.4, on: .main, in: .common).autoconnect()

    var body: some View {
        HStack(spacing: 5) {
            ForEach(0..<3, id: \.self) { i in
                Capsule()
                    .fill(Theme.textTertiary)
                    .frame(width: 7, height: 7)
                    .scaleEffect(reduceMotion ? 0.8 : (phase == i ? 1 : 0.6))
                    .opacity(reduceMotion ? 0.6 : (phase == i ? 1 : 0.4))
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.4), value: phase)
            }
        }
        .padding(4)
        .onReceive(timer) { _ in phase = (phase + 1) % 3 }
    }
}

/// 流式光标：闪烁的竖块（reduce-motion 下常显）。
struct StreamingCursor: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var on = true
    private let timer = Timer.publish(every: 0.5, on: .main, in: .common).autoconnect()

    var body: some View {
        Text("▍")
            .font(.system(size: 14, weight: .medium))
            .foregroundStyle(Theme.accent)
            .opacity(reduceMotion ? 0.7 : (on ? 1 : 0))
            .onReceive(timer) { _ in on.toggle() }
    }
}

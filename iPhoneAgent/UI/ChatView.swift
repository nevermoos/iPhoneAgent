// iPhoneAgent · UI Layer
// 聊天详情：消息列表 + 工具中间态 + 输入框，绑定 ChatManager。

import SwiftUI

struct ChatView: View {
    let conversation: Conversation

    @StateObject private var manager: ChatManager
    @State private var draft = ""

    init(conversation: Conversation) {
        self.conversation = conversation
        _manager = StateObject(wrappedValue: AppEnvironment.shared.manager(for: conversation.id))
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: Theme.spacing) {
                        ForEach(manager.messages) { message in
                            if let info = message.toolCall {
                                ToolCallView(info: info)
                            } else {
                                MessageBubble(message: message)
                            }
                        }
                    }
                    .padding(.horizontal)
                    .padding(.top, Theme.spacing)
                }
                .onChange(of: manager.messages.count) { _ in
                    if let last = manager.messages.last {
                        withAnimation { proxy.scrollTo(last.id, anchor: .bottom) }
                    }
                }
            }

            if let status = manager.toolStatus {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(status).font(Theme.fontCaption).foregroundStyle(Theme.textSecondary)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal).padding(.bottom, 4)
            }

            ComposerBar(text: $draft, isProcessing: manager.isProcessing) {
                let text = draft
                draft = ""
                Task { await manager.send(text) }
            }
        }
        .navigationTitle(conversation.title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

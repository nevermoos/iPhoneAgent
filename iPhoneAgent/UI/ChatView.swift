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

            if conversation.messages.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(Self.suggestions, id: \.self) { s in
                            Button {
                                Task { await manager.send(s) }
                            } label: {
                                Text(s)
                                    .font(Theme.fontCaption)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(Theme.bubbleAssistant)
                                    .foregroundStyle(Theme.textPrimary)
                                    .clipShape(Capsule())
                            }
                        }
                    }
                    .padding(.horizontal)
                }
                .padding(.bottom, 4)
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

    private static let suggestions = [
        "我最近运动了多少？",
        "昨晚睡了多久？",
        "我现在的地理位置在哪？",
        "找找最近拍的照片并分析内容"
    ]
}

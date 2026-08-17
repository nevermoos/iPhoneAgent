// iPhoneAgent · UI Layer
// 根视图：导航到会话列表，按选择进入聊天。

import SwiftUI

struct ContentView: View {
    @State private var conversations: [Conversation] = []
    @State private var selection: Conversation?
    @State private var showChat = false

    var body: some View {
        NavigationStack {
            ConversationListView(
                conversations: $conversations,
                onOpen: { conv in
                    selection = conv
                    showChat = true
                }
            )
            .navigationDestination(isPresented: $showChat) {
                if let conv = selection {
                    ChatView(conversation: conv)
                }
            }
        }
        .tint(Theme.accent)
        .task { reload() }
    }

    private func reload() {
        conversations = (try? AppEnvironment.shared.store.loadAll()) ?? []
    }
}

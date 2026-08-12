// iPhoneAgent · UI Layer
// 会话列表：展示历史对话、新建对话、删除。

import SwiftUI

struct ConversationListView: View {
    @Binding var conversations: [Conversation]
    let onOpen: (Conversation) -> Void

    var body: some View {
        List {
            ForEach(conversations) { conv in
                Button {
                    onOpen(conv)
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(conv.title).font(.headline)
                        Text(subtitle(for: conv))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .onDelete { indexSet in
                for i in indexSet {
                    let conv = conversations[i]
                    try? AppEnvironment.shared.store.delete(conv.id)
                }
                conversations.remove(atOffsets: indexSet)
            }
        }
        .navigationTitle("对话")
        .overlay {
            if conversations.isEmpty {
                ContentUnavailableView(
                    "还没有对话",
                    systemImage: "bubble.left.and.bubble.right",
                    description: Text("点击右上角“新建对话”，开始分析你的健康与照片。")
                )
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                NavigationLink {
                    SettingsView()
                } label: {
                    Image(systemName: "gearshape")
                        .foregroundStyle(Theme.accent)
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    let cm = AppEnvironment.shared.managerForNew()
                    let conv = cm.session.conversation
                    conversations.insert(conv, at: 0)
                    onOpen(conv)
                } label: {
                    Image(systemName: "square.and.pencil")
                }
            }
        }
    }

    private func subtitle(for conv: Conversation) -> String {
        if let last = conv.messages.last, !last.text.isEmpty {
            return String(last.text.prefix(40))
        }
        return "无消息"
    }
}

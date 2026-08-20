// iPhoneAgent · UI Layer
// 聊天 Tab 根视图：直接展示会话列表（列表内部自带 NavigationStack 导航到聊天页）。

import SwiftUI

struct ContentView: View {
    @State private var conversations: [Conversation] = []
    @AppStorage("appearance") private var appearanceRaw = AppearanceMode.system.rawValue

    private var appearance: AppearanceMode {
        AppearanceMode(rawValue: appearanceRaw) ?? .system
    }

    var body: some View {
        ConversationListView(conversations: $conversations)
            .tint(Theme.accent)
            .preferredColorScheme(appearance.colorScheme)
            .task { reload() }
    }

    private func reload() {
        conversations = (try? AppEnvironment.shared.store.loadAll()) ?? []
    }
}

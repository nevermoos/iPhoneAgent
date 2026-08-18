// iPhoneAgent · UI Layer
// 对话列表（设计稿 01）：顶部齿轮 + 铅笔操作栏、大标题「对话」、隐私说明卡、
// 以及整宽白色对话卡片（图标底衬 + 标题/日期 + 摘要 + 右箭头）。

import SwiftUI

struct ConversationListView: View {
    @Binding var conversations: [Conversation]
    var onOpen: ((Conversation) -> Void)? = nil
    @State private var path = NavigationPath()
    @State private var showNewChat = false

    var body: some View {
        NavigationStack(path: $path) {
            List {
                // 隐私说明卡（设计稿 PrivacyCard）
                privacyCard
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(top: 4, leading: 20, bottom: 14, trailing: 20))
                    .listRowBackground(Color.clear)

                ForEach($conversations) { $conv in
                    row(for: $conv)
                        .listRowSeparator(.hidden)
                        .listRowInsets(EdgeInsets(top: 7, leading: 20, bottom: 7, trailing: 20))
                        .listRowBackground(Color.clear)
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            Button(role: .destructive) {
                                if let idx = conversations.wrappedValue.firstIndex(where: { $0.id == conv.wrappedValue.id }) {
                                    conversations.wrappedValue.remove(at: idx)
                                }
                            } label: { Label("删除", systemImage: "trash") }
                        }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("对话")
            .navigationBarTitleDisplayMode(.large)
            .navigationDestination(for: Conversation.self) { conv in
                ChatView(conversation: conv)
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    NavigationLink { SettingsView() } label: {
                        Image(systemName: "gearshape")
                            .font(.system(size: 18, weight: .medium))
                            .foregroundStyle(Theme.textPrimary)
                            .frame(width: 44, height: 44)
                    }
                }
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        let new = AppEnvironment.shared.newConversation()
                        conversations.insert(new, at: 0)
                        onOpen?(new)
                    } label: {
                        Image(systemName: "square.and.pencil")
                            .font(.system(size: 18, weight: .medium))
                            .foregroundStyle(Theme.textPrimary)
                            .frame(width: 44, height: 44)
                    }
                }
            }
        }
    }

    // MARK: - 隐私说明卡
    private var privacyCard: some View {
        HStack(spacing: 10) {
            Image(systemName: "lock.shield")
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(Theme.accent)
                .frame(width: 24, height: 24)
            Text("所有分析都在本机完成，健康与照片数据不会上传云端。")
                .font(Theme.fontCaption)
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(12)
        .surfaceCard(radius: 14, elevation: .card)
    }

    // MARK: - 对话卡片
    private func row(for conv: Binding<Conversation>) -> some View {
        NavigationLink {
            ChatView(conversation: conv.wrappedValue)
        } label: {
            HStack(spacing: 12) {
                IconTile(systemName: Self.iconName(for: conv.wrappedValue),
                         tint: Self.iconTint(for: conv.wrappedValue))
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(conv.wrappedValue.title)
                            .font(Theme.fontHeadline)
                            .foregroundStyle(Theme.textPrimary)
                            .lineLimit(1)
                        Text("·")
                            .font(Theme.fontCaption)
                            .foregroundStyle(Theme.textTertiary)
                        Text(conv.wrappedValue.relativeDate)
                            .font(Theme.fontCaption)
                            .foregroundStyle(Theme.textTertiary)
                        Spacer(minLength: 0)
                    }
                    Text(conv.wrappedValue.previewText)
                        .font(Theme.fontCaption)
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(2)
                }
                Image(systemName: "chevron.right")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.textTertiary)
                    .frame(width: 20, height: 20)
            }
            .padding(14)
            .surfaceCard(radius: Theme.radiusCard, elevation: .card)
        }
        .buttonStyle(.plain)
    }

    // MARK: - 图标选择（按对话内容贴合设计稿三类切片）
    static func iconName(for conv: Conversation) -> String {
        let t = (conv.title + conv.previewText).lowercased()
        if t.contains("健康") || t.contains("步数") || t.contains("心率") || t.contains("睡眠") {
            return "heart.fill"
        }
        if t.contains("照片") || t.contains("相册") || t.contains("photo") {
            return "photo.fill"
        }
        if t.contains("位置") || t.contains("地点") || t.contains("location") {
            return "location.fill"
        }
        return "sparkles"
    }

    static func iconTint(for conv: Conversation) -> Color {
        let t = (conv.title + conv.previewText).lowercased()
        if t.contains("健康") || t.contains("步数") || t.contains("心率") || t.contains("睡眠") {
            return Theme.danger
        }
        if t.contains("照片") || t.contains("相册") || t.contains("photo") {
            return Theme.photoBlue
        }
        if t.contains("位置") || t.contains("地点") || t.contains("location") {
            return Theme.statusGreen
        }
        return Theme.accent
    }
}

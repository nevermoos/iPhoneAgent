// iPhoneAgent · UI Layer
// 对话列表（设计稿 01）：大标题「聊天」+ 右上角正圆新增按钮、隐私说明卡、
// 整宽白色对话卡片（图标底衬 + 标题/日期 + 摘要，无右侧箭头）。
// 点击卡片继续对话；长按可重命名 / 删除。

import SwiftUI

struct ConversationListView: View {
    @Binding var conversations: [Conversation]
    @State private var selected: Conversation?
    @State private var renameTarget: Conversation?
    @State private var renameText = ""

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // 顶部标题 + 新增按钮固定，不随列表滚动。
                header
                    .padding(.horizontal, Theme.spacing)
                    .padding(.top, 4)
                    .padding(.bottom, 12)

                ScrollView {
                    VStack(spacing: 12) {
                        privacyCard
                        ForEach(conversations) { conv in
                            row(for: conv)
                        }
                    }
                    .padding(.horizontal, Theme.spacing)
                    .padding(.bottom, 24)
                }
            }
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("聊天")
            .toolbar(.hidden, for: .navigationBar)
            // 一级页面显式显示底部 Tab 栏，返回时与页面同步出现。
            .toolbar(.visible, for: .tabBar)
            .navigationDestination(item: $selected) { conv in
                ChatView(conversation: conv)
                    .toolbar(.hidden, for: .tabBar)
            }
            .alert("重命名对话", isPresented: Binding(
                get: { renameTarget != nil },
                set: { if !$0 { renameTarget = nil } }
            )) {
                TextField("对话名称", text: $renameText)
                Button("取消", role: .cancel) { renameTarget = nil }
                Button("保存") {
                    if let target = renameTarget {
                        rename(target, to: renameText)
                    }
                    renameTarget = nil
                }
            } message: {
                Text("为这段对话设置一个新的名称")
            }
        }
    }

    // MARK: - 头部（与照片 / 人脉 / 设置页标题同一位置对齐）

    private var header: some View {
        HStack {
            Text("聊天")
                .font(Theme.fontLargeTitle)
                .foregroundStyle(Theme.textPrimary)
            Spacer()
            Button {
                newChat()
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.black)
                    .frame(width: 40, height: 40)
                    .background(Color.white, in: Circle())
                    .overlay(Circle().stroke(Theme.hairline, lineWidth: 0.8))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("新建对话")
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

    // MARK: - 对话卡片（无箭头）

    private func row(for conv: Conversation) -> some View {
        Button {
            selected = conv
        } label: {
            HStack(spacing: 12) {
                IconTile(systemName: Self.iconName(for: conv),
                         tint: Self.iconTint(for: conv))
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(conv.title)
                            .font(Theme.fontHeadline)
                            .foregroundStyle(Theme.textPrimary)
                            .lineLimit(1)
                        Text("·")
                            .font(Theme.fontCaption)
                            .foregroundStyle(Theme.textTertiary)
                        Text(conv.relativeDate)
                            .font(Theme.fontCaption)
                            .foregroundStyle(Theme.textTertiary)
                        Spacer(minLength: 0)
                    }
                    Text(conv.previewText)
                        .font(Theme.fontCaption)
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(14)
            .surfaceCard(radius: Theme.radiusCard, elevation: .card)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button {
                renameText = conv.title
                renameTarget = conv
            } label: { Label("重命名", systemImage: "pencil") }
            Button(role: .destructive) {
                deleteConversation(conv)
            } label: { Label("删除", systemImage: "trash") }
        }
    }

    // MARK: - 行为

    private func newChat() {
        let new = AppEnvironment.shared.newConversation()
        try? AppEnvironment.shared.store.save(new)
        conversations.insert(new, at: 0)
        selected = new
    }

    private func deleteConversation(_ conv: Conversation) {
        conversations.removeAll { $0.id == conv.id }
        try? AppEnvironment.shared.store.delete(conv.id)
    }

    private func rename(_ conv: Conversation, to newTitle: String) {
        let t = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        var updated = conv
        updated.title = t
        updated.updatedAt = Date()
        if let idx = conversations.firstIndex(where: { $0.id == conv.id }) {
            conversations[idx] = updated
        }
        try? AppEnvironment.shared.store.save(updated)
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

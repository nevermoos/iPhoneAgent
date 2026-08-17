// iPhoneAgent · UI Layer
// 聊天主页：空态英雄态（居中问候 + 建议 chips），有消息则为流式转录。
// 参考 Noema 的 ChatView 交互逻辑（英雄态、建议、停止/重生成）。

import SwiftUI

struct ChatView: View {
    let conversation: Conversation
    @StateObject private var manager: ChatManager
    @State private var draft: String = ""
    @State private var scrollProxy: ScrollViewProxy?

    @Namespace private var bottomID

    init(conversation: Conversation) {
        self.conversation = conversation
        _manager = StateObject(wrappedValue: AppEnvironment.shared.manager(for: conversation.id))
    }

    private var isEmpty: Bool { manager.messages.isEmpty }

    /// 当前生效引擎状态（用于在 UI 上标注是否为回退/演示）。
    private var engineStatus: EngineStatus { AppEnvironment.shared.effectiveEngineStatus }

    private var lastAssistantIndex: Int? {
        manager.messages.lastIndex(where: { $0.role == .assistant && $0.toolCall == nil })
    }

    private var canRegenerate: Bool {
        guard !manager.isProcessing else { return false }
        let msgs = manager.messages
        guard let last = msgs.last, last.role == .assistant, last.toolCall == nil else { return false }
        return msgs.contains(where: { $0.role == .user })
    }

    var body: some View {
        VStack(spacing: 0) {
            if isEmpty {
                hero
            } else {
                transcript
            }
            ComposerBar(
                text: $draft,
                isProcessing: manager.isProcessing,
                onSend: { send() },
                onStop: { manager.cancel() }
            )
        }
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle(isEmpty ? "" : manager.session.conversation.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !isEmpty && canRegenerate {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { manager.regenerate() } label: {
                        Image(systemName: "arrow.clockwise")
                            .foregroundStyle(Theme.accent)
                    }
                }
            }
        }
        .onChange(of: manager.messages) { _, _ in scrollToBottom() }
    }

    // MARK: - 英雄态（空对话）

    private var hero: some View {
        ScrollView {
            VStack(spacing: 22) {
                Spacer(minLength: 36)
                Image(systemName: "sparkles")
                    .font(.system(size: 40, weight: .light))
                    .foregroundStyle(Theme.accentGradient)
                    .frame(width: 84, height: 84)
                    .background(Theme.accentSoft, in: Circle())

                VStack(spacing: 6) {
                    Text("你的端侧 AI 助手")
                        .font(Theme.fontTitle)
                    Text("所有推理都在本机完成，可分析你的健康、照片与位置，数据不出设备。")
                        .font(Theme.fontBody)
                        .foregroundStyle(Theme.textSecondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 320)
                }

                engineStatusChip

                suggestionChips
                Spacer(minLength: 36)
            }
            .padding()
            .frame(maxWidth: .infinity)
        }
    }

    private var suggestionChips: some View {
        VStack(spacing: 10) {
            ForEach(Self.suggestions, id: \.self) { s in
                Button { send(s) } label: {
                    HStack(spacing: 10) {
                        Image(systemName: Self.icon(for: s))
                            .foregroundStyle(Theme.accent)
                            .frame(width: 22)
                        Text(s)
                            .foregroundStyle(Theme.textPrimary)
                            .font(Theme.fontBody)
                        Spacer()
                        Image(systemName: "arrow.up.right")
                            .foregroundStyle(Theme.textTertiary)
                            .font(.footnote)
                    }
                    .padding(12)
                    .glassPill(cornerRadius: Theme.radius)
                }
            }
        }
        .padding(.horizontal)
    }

    // MARK: - 转录（有消息）

    private var transcript: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 10) {
                    if engineStatus.isFallback {
                        fallbackBanner
                            .padding(.bottom, 4)
                            .id("fallback-banner")
                    }
                    ForEach(Array(manager.messages.enumerated()), id: \.element.id) { index, message in
                        if let info = message.toolCall {
                            ToolCallView(info: info)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .id(message.id)
                        } else {
                            MessageBubble(message: message, isStreaming: isStreaming(index: index))
                                .frame(maxWidth: .infinity, alignment: message.role == .user ? .trailing : .leading)
                                .id(message.id)
                        }
                    }
                    Color.clear.frame(height: 1).id(bottomID)
                }
                .padding(.horizontal, Theme.spacing)
                .padding(.top, 10)
            }
            .onAppear { scrollProxy = proxy }
        }
    }

    // MARK: - 引擎状态徽标

    /// 英雄态下的小徽标：实时引擎名 + 状态色点。
    private var engineStatusChip: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(engineStatus.isFallback ? Theme.warning : Theme.success)
                .frame(width: 7, height: 7)
            Text(engineStatus.isFallback ? "演示引擎（回退）" : engineStatus.displayName)
                .font(Theme.fontCaption)
                .foregroundStyle(Theme.textSecondary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Theme.quietSurface, in: Capsule())
    }

    /// 转录顶部的回退提示条：点击可跳设置切换引擎。
    private var fallbackBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(Theme.warning)
                .font(.caption)
            VStack(alignment: .leading, spacing: 2) {
                Text("当前为演示引擎（回退）")
                    .font(Theme.fontCaption)
                    .foregroundStyle(Theme.textPrimary)
                if case .fallback(_, let reason) = engineStatus {
                    Text(reason)
                        .font(Theme.fontCaption2)
                        .foregroundStyle(Theme.textTertiary)
                        .lineLimit(2)
                }
            }
            Spacer()
        }
        .padding(10)
        .cardSurface(cornerRadius: Theme.radiusControl)
    }

    // MARK: - 行为

    private func send(_ text: String? = nil) {
        let content = (text ?? draft).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !content.isEmpty else { return }
        draft = ""
        Task { await manager.send(content) }
        scrollToBottom()
    }

    private func isStreaming(index: Int) -> Bool {
        manager.isProcessing && index == lastAssistantIndex
    }

    private func scrollToBottom() {
        withAnimation(.easeOut(duration: 0.25)) {
            scrollProxy?.scrollTo(bottomID, anchor: .bottom)
        }
    }

    // MARK: - 建议词

    static let suggestions: [String] = [
        "分析我最近一周的健康数据",
        "我手机里有哪些照片？",
        "我现在大概在哪里？",
        "帮我总结今天的步数"
    ]

    static func icon(for suggestion: String) -> String {
        if suggestion.contains("健康") { return "heart.fill" }
        if suggestion.contains("照片") { return "photo.on.rectangle.angled" }
        if suggestion.contains("位置") || suggestion.contains("哪里") { return "location.fill" }
        return "chart.bar.fill"
    }
}

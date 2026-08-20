// iPhoneAgent · UI Layer
// 聊天主页：空态英雄态（应用图标 + 问候 + 引擎状态 + 建议 chips），
// 有消息则为流式转录（工具调用卡 + 消息气泡）。视觉还原设计稿 02 / 03。

import SwiftUI
import PhotosUI

struct ChatView: View {
    let conversation: Conversation
    @StateObject private var manager: ChatManager
    @State private var draft: String = ""
    @State private var scrollProxy: ScrollViewProxy?
    /// 用户从相册选中的图片（降采样后的 JPEG Data）；nil 表示未选图。
    @State private var pickedImage: Data?
    /// PhotosPicker 选择项；onChange 时加载为 pickedImage。
    @State private var photoSelection: PhotosPickerItem?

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
                pickedImage: $pickedImage,
                photoSelection: $photoSelection,
                multimodalEnabled: multimodalEnabled,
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

    // MARK: - 英雄态（空对话，设计稿 02）

    private var hero: some View {
        ScrollView {
            VStack(spacing: 22) {
                Spacer(minLength: 36)
                // 应用图标切片（圆角方块 + 渐变 + 图标）
                Image(systemName: "sparkles")
                    .font(.system(size: 34, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 80, height: 80)
                    .background(
                        Theme.accentGradient,
                        in: RoundedRectangle(cornerRadius: 20, style: .continuous)
                    )
                    .shadow(color: Theme.accent.opacity(0.25), radius: 16, y: 6)

                VStack(spacing: 8) {
                    Text("你的端侧 AI 助手")
                        .font(Theme.fontTitle)
                        .foregroundStyle(Theme.textPrimary)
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
            .padding(.horizontal, Theme.spacing)
            .frame(maxWidth: .infinity)
        }
    }

    private var suggestionChips: some View {
        VStack(spacing: 10) {
            ForEach(Self.suggestions, id: \.self) { s in
                Button { send(s) } label: {
                    HStack(spacing: 12) {
                        Image(systemName: Self.icon(for: s))
                            .foregroundStyle(Self.iconTint(for: s))
                            .font(.system(size: 18, weight: .medium))
                            .frame(width: 22)
                        Text(s)
                            .foregroundStyle(Theme.textPrimary)
                            .font(Theme.fontBody)
                        Spacer(minLength: 0)
                    }
                    .padding(14)
                    .glassPill(cornerRadius: Theme.radiusBubble)
                }
            }
        }
        .padding(.horizontal, 2)
    }

    // MARK: - 转录（有消息，设计稿 03）

    private var transcript: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 10) {
                    if !engineStatus.isOperational {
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

    // MARK: - 引擎状态徽标（设计稿 EngineChip）

    private var engineStatusChip: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(engineStatus.isOperational ? Theme.success : Theme.danger)
                .frame(width: 7, height: 7)
            Text(engineStatus.displayName)
                .font(Theme.fontCaption)
                .foregroundStyle(Theme.textSecondary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(
            engineStatus.isOperational ? Theme.accentSoft : Theme.dangerTint,
            in: Capsule()
        )
    }

    /// 转录顶部的引擎提示条：当引擎不可用时提示用户。
    private var fallbackBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(Theme.warning)
                .font(.system(size: 16, weight: .medium))
            VStack(alignment: .leading, spacing: 2) {
                Text(engineStatus.displayName)
                    .font(Theme.fontCaption)
                    .foregroundStyle(Theme.textPrimary)
                if let reason = engineStatus.reason {
                    Text(reason)
                        .font(Theme.fontCaption2)
                        .foregroundStyle(Theme.textTertiary)
                        .lineLimit(2)
                }
            }
            Spacer()
        }
        .padding(12)
        .surfaceCard(radius: Theme.radiusRow, elevation: .card)
    }

    // MARK: - 行为

    private func send(_ text: String? = nil) {
        let content = (text ?? draft).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !content.isEmpty else { return }
        let images = pickedImage.map { [$0] } ?? []
        draft = ""
        pickedImage = nil
        photoSelection = nil
        Task { await manager.send(content, images: images) }
        scrollToBottom()
    }

    /// 当前启用的端侧模型是否支持多模态（决定 ComposerBar「+」选图按钮显隐）。
    /// 非多模态模型不带「+」按钮，避免用户选图后却被纯文本模型忽略。
    private var multimodalEnabled: Bool {
        guard let id = AppEnvironment.shared.modelManager.enabledModelID,
              let item = ModelCatalog.all.first(where: { $0.id == id }) else {
            return false
        }
        return item.isMultimodal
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

    static func iconTint(for suggestion: String) -> Color {
        if suggestion.contains("健康") { return Theme.danger }
        if suggestion.contains("照片") { return Theme.photoBlue }
        if suggestion.contains("位置") || suggestion.contains("哪里") { return Theme.statusGreen }
        return Theme.accent
    }
}

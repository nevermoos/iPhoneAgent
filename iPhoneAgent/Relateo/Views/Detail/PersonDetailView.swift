import SwiftUI
import SwiftData
import UIKit

/// 人脉详情页：沉浸式 Hero + 标签 / 统计 / AI 总结 / 关键瞬间 + 底部操作栏。
///
/// 对应设计稿「人物详情」：
/// - 顶部蓝色渐变 Hero（居中大头像 + 姓名 + 「身份 · 地区」副标题）；
/// - 标签胶囊行（彩色同色系浅底深字）；
/// - 三栏统计卡（照片 / 对话 / 关联）；
/// - AI 总结卡（带「本地运行」绿色徽标）；
/// - 关键瞬间卡（彩色圆点 + 标题 + 日期 · 渠道）；
/// - 底部固定操作栏：编辑 + AI 对话（创建以该人脉为题的对话）。
struct PersonDetailView: View {
    let personID: UUID
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @StateObject private var viewModel: PersonDetailViewModel

    @State private var showDeleteConfirmation = false
    @State private var shareText: String?
    @State private var showShare = false

    init(personID: UUID) {
        self.personID = personID
        _viewModel = StateObject(wrappedValue: PersonDetailViewModel(personID: personID))
    }

    var body: some View {
        FullScreenContainer(content: {
            Group {
                if let person = viewModel.person {
                    detailContent(person)
                } else {
                    ProgressView("加载中…")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }, background: .material(), topInset: false)
        .immersiveToolbar()
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .task { viewModel.load(context: modelContext) }
        .relateoErrorAlert(message: $viewModel.errorMessage)
        .alert("确认删除", isPresented: $showDeleteConfirmation) {
            Button("删除", role: .destructive) {
                viewModel.delete(context: modelContext)
                Haptics.notify(.warning)
                dismiss()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("删除后该人脉及其图片将无法恢复。")
        }
        .sheet(isPresented: $showShare) {
            if let shareText {
                ActivityView(items: [shareText])
            }
        }
    }

    // MARK: - 内容

    @ViewBuilder
    private func detailContent(_ person: Person) -> some View {
        ScrollView {
            VStack(spacing: 0) {
                hero(person)
                VStack(spacing: Spacing.md) {
                    if !person.tags.isEmpty {
                        tagChips(person)
                    }
                    statsCard(person)
                    aiSummaryCard(person)
                    keyMoments(person)
                    InfoCard(person: person)
                    Text("来源：\(person.sourceType.displayName) · 创建于 \(person.createdAt.shortString)")
                        .appStyle(.caption2)
                        .bodyTextSafe()
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, Spacing.xs)
                }
                .padding(.top, Spacing.lg)
                .padding(.bottom, 120) // 留给底部操作栏
            }
        }
        .scrollContentBackground(.hidden)
        .safeAreaInset(edge: .bottom) {
            bottomActionBar(person)
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                HStack(spacing: Spacing.sm) {
                    Button {
                        shareText = "\(person.name)（relateo 人脉）"
                        showShare = true
                    } label: {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .accessibilityLabel("分享")
                    NavigationLink(value: Route.personEdit(id: person.id)) {
                        Image(systemName: "pencil")
                    }
                    .accessibilityLabel("编辑")
                    Menu {
                        Button(role: .destructive) {
                            showDeleteConfirmation = true
                        } label: {
                            Label("删除", systemImage: "trash")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                }
            }
        }
    }

    /// 沉浸式 Hero：蓝色渐变背景 + 居中大头像 + 姓名 + 「身份 · 地区」。
    @ViewBuilder
    private func hero(_ person: Person) -> some View {
        let matched = person.id.uuidString
        ZStack {
            LinearGradient(colors: [Color.appPrimary, Color.appPrimary.opacity(0.55)],
                           startPoint: .topLeading,
                           endPoint: .bottomTrailing)
                .frame(height: 320)
                .ignoresSafeArea(.container, edges: .top)
                .visualEffect { content, proxy in
                    content.offset(y: proxy.frame(in: .scrollView).minY > 0
                                  ? proxy.frame(in: .scrollView).minY * 0.4
                                  : 0)
                }

            VStack(spacing: Spacing.sm) {
                AvatarView(data: person.avatarData, name: person.name, size: 120, matchedID: matched)
                    .overlay(Circle().stroke(.white, lineWidth: 4))
                    .shadow(color: .black.opacity(0.18), radius: 12, y: 4)
                Text(person.name)
                    .font(.appTitle)
                    .foregroundStyle(.white)
                    .largeTitleSafe()
                Text(subtitle(for: person))
                    .font(.appSubhead)
                    .foregroundStyle(.white.opacity(0.92))
                    .bodyTextSafe()
            }
            .padding(.top, Spacing.xxl)
        }
        .frame(height: 320)
    }

    /// 副标题：「身份 · 地区」，两者皆空回退签名 / 来源。
    private func subtitle(for person: Person) -> String {
        var parts: [String] = []
        if let role = person.role?.nonEmpty { parts.append(role) }
        if let region = person.region?.nonEmpty { parts.append(region) }
        if parts.isEmpty {
            if let signature = person.signature?.nonEmpty { return signature }
            return "来源：\(person.sourceType.displayName)"
        }
        return parts.joined(separator: " · ")
    }

    // MARK: - 标签胶囊

    private func tagChips(_ person: Person) -> some View {
        HStack(spacing: Spacing.xs) {
            ForEach(Array(person.tags), id: \.id) { tag in
                let color = Color(hex: tag.colorHex)
                Text(tag.name)
                    .font(.appCaption)
                    .padding(.horizontal, Spacing.sm)
                    .padding(.vertical, Spacing.xxs)
                    .background(color.opacity(0.15), in: Capsule())
                    .foregroundStyle(color)
            }
        }
        .frame(maxWidth: .infinity, alignment: .center)
    }

    // MARK: - 统计卡（照片 / 对话 / 关联）

    private func statsCard(_ person: Person) -> some View {
        HStack(spacing: 0) {
            statItem(count: person.images.count, label: "照片")
            Divider().frame(height: 32)
            statItem(count: viewModel.conversationCount, label: "对话")
            Divider().frame(height: 32)
            statItem(count: viewModel.associationCount, label: "关联")
        }
        .padding(.vertical, Spacing.md)
        .frame(maxWidth: .infinity)
        .background(Color.appSurface, in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
        .appShadow(.floating)
    }

    private func statItem(count: Int, label: String) -> some View {
        VStack(spacing: Spacing.xxs) {
            Text("\(count)")
                .font(.appTitle)
                .foregroundStyle(Color.appTextPrimary)
            Text(label)
                .font(.appCaption)
                .foregroundStyle(Color.appTextSecondary)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - AI 总结卡（本地运行徽标）

    private func aiSummaryCard(_ person: Person) -> some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            HStack(spacing: Spacing.xs) {
                Image(systemName: "sparkles")
                    .foregroundStyle(Color.appPrimary)
                Text("AI 总结")
                    .appStyle(.headline)
                    .foregroundStyle(Color.appTextPrimary)
                Spacer()
                HStack(spacing: 4) {
                    Circle().fill(Color.appSuccess).frame(width: 6, height: 6)
                    Text("本地运行")
                        .appStyle(.caption2)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Color.appSuccess.opacity(0.15), in: Capsule())
                .foregroundStyle(Color.appSuccess)
            }
            Text(summaryText(for: person))
                .appStyle(.subheadline)
                .foregroundStyle(Color.appTextSecondary)
                .bodyTextSafe()
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(Spacing.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.appSurface, in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
        .appShadow(.floating)
    }

    private func summaryText(for person: Person) -> String {
        if let bio = person.bio?.nonEmpty, !bio.isEmpty {
            return bio
        }
        return "暂无 AI 总结。编辑以补充经历、爱好与标签，即可生成更丰富的人物洞察。"
    }

    // MARK: - 关键瞬间

    @ViewBuilder
    private func keyMoments(_ person: Person) -> some View {
        let moments = person.moments.sorted { $0.occurredAt > $1.occurredAt }
        let hasMoments = !moments.isEmpty
        let hasImages = !person.images.isEmpty
        if hasMoments || hasImages {
            VStack(alignment: .leading, spacing: Spacing.sm) {
                Text("关键瞬间")
                    .appStyle(.headline)
                    .foregroundStyle(Color.appTextPrimary)
                    .frame(maxWidth: .infinity, alignment: .leading)

                if hasMoments {
                    VStack(spacing: Spacing.xs) {
                        ForEach(moments.prefix(8), id: \.createdAt) { moment in
                            momentRow(moment)
                        }
                    }
                    .padding(Spacing.md)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.appSurface, in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
                    .appShadow(.floating)
                }

                if hasImages {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: Spacing.sm) {
                            ForEach(person.images.prefix(12), id: \.id) { image in
                                momentThumb(image)
                            }
                        }
                        .padding(.vertical, Spacing.xxs)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func momentRow(_ moment: PersonMoment) -> some View {
        HStack(alignment: .top, spacing: Spacing.sm) {
            // 彩色圆点（按标题哈希取调色板）
            Circle()
                .fill(AvatarPalette.color(for: moment.title))
                .frame(width: 10, height: 10)
                .padding(.top, 5)
            VStack(alignment: .leading, spacing: 2) {
                Text(moment.title)
                    .font(.appSubhead)
                    .foregroundStyle(Color.appTextPrimary)
                Text("\(moment.occurredAt.shortString)\(moment.channel.isEmpty ? "" : " · \(moment.channel)")")
                    .font(.appCaption)
                    .foregroundStyle(Color.appTextTertiary)
            }
            Spacer(minLength: 0)
        }
    }

    private func momentThumb(_ image: PersonImage) -> some View {
        Group {
            if let ui = UIImage(data: image.imageData) {
                Image(uiImage: ui)
                    .resizable()
                    .scaledToFill()
            } else {
                Color.appSeparator
            }
        }
        .frame(width: 96, height: 96)
        .clipShape(RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
    }

    // MARK: - 底部操作栏（编辑 + AI 对话）

    private func bottomActionBar(_ person: Person) -> some View {
        HStack(spacing: Spacing.md) {
            NavigationLink(value: Route.personEdit(id: person.id)) {
                Text("编辑")
                    .font(.appHeadline)
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .background(RoundedRectangle(cornerRadius: Radius.md).fill(Color.appPrimary.gradient))
            }
        }
        .padding(.horizontal, Spacing.md)
        .padding(.top, Spacing.xs)
        .padding(.bottom, Spacing.sm)
        .background(.ultraThinMaterial)
    }

}

/// 信息卡：展示可读字段。
private struct InfoCard: View {
    let person: Person

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            if let nickname = person.nickname?.nonEmpty {
                row(title: "微信昵称", value: nickname)
            }
            if let role = person.role?.nonEmpty {
                row(title: "身份 / 职业", value: role)
            }
            if let region = person.region?.nonEmpty {
                row(title: "地区", value: region)
            }
            if let signature = person.signature?.nonEmpty {
                row(title: "个性签名", value: signature)
            }
            if let bio = person.bio?.nonEmpty {
                row(title: "经历 / 爱好", value: bio)
            }
        }
        .padding(Spacing.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.appSurface, in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
        .appShadow(.floating)
    }

    private func row(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: Spacing.xxs) {
            Text(title)
                .appStyle(.caption)
            Text(value)
                .appStyle(.subheadline)
                .bodyTextSafe()
        }
    }
}

/// 系统分享面板（UIActivityViewController 封装）。
private struct ActivityView: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

#Preview {
    NavigationStack {
        PersonDetailView(personID: Person.preview().id)
            .modelContainer(.preview)
    }
}

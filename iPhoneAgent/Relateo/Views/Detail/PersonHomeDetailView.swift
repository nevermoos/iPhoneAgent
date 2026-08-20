// iPhoneAgent · UI Layer
// 人脉详情页（设计稿 04）：返回 + 标题 + 右上更多 icon；下方居中圆形彩色头像 + 姓名 +
// 关系 · 地区 副标题；3 列白卡统计（合影/视频/通话）；关系标签胶囊；
// 「最近合影」横向缩略图；底部固定渐变 CTA「问 AI 关于 XX」。
//
// 与原 PersonDetailView 的差异：去掉蓝色渐变 hero 沉浸式，改为「浅色背景 + 居中头像 + 居中文字」结构；
// 统计简化为 3 栏（合影/视频/通话），关掉 AI 总结卡和关键瞬间列表（设计稿只显示最近合影缩略图）；
// 底部 CTA 改为单条「问 AI 关于 XX」。

import SwiftUI
import SwiftData
import UIKit

struct PersonHomeDetailView: View {
    let personID: UUID

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @StateObject private var viewModel: PersonDetailViewModel

    @State private var showDeleteConfirmation = false
    @State private var showEdit = false

    init(personID: UUID) {
        self.personID = personID
        _viewModel = StateObject(wrappedValue: PersonDetailViewModel(personID: personID))
    }

    var body: some View {
        FullScreenContainer {
            Group {
                if let person = viewModel.person {
                    content(person)
                } else {
                    ProgressView("加载中…")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .task { viewModel.load(context: modelContext) }
        .alert("确认删除", isPresented: $showDeleteConfirmation) {
            Button("删除", role: .destructive) {
                viewModel.delete(context: modelContext)
                dismiss()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("删除后该人脉及其图片将无法恢复。")
        }
    }

    // MARK: - 主体

    @ViewBuilder
    private func content(_ person: Person) -> some View {
        ScrollView {
            VStack(spacing: 0) {
                topBar(person)
                hero(person)
                Spacer().frame(height: 18)
                statsCard(person)
                if !person.tags.isEmpty {
                    Spacer().frame(height: 22)
                    tagSection(person)
                }
                if !person.images.isEmpty {
                    Spacer().frame(height: 22)
                    recentSection(person)
                }
                Spacer().frame(height: 140) // 留给底部 CTA
            }
            .padding(.vertical, 8)
        }
        .safeAreaInset(edge: .bottom) {
            askAICTA(person)
        }
    }

    // MARK: - 顶栏（返回 + 标题 + 更多）

    private func topBar(_ person: Person) -> some View {
        HStack {
            Button {
                dismiss()
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .frame(width: 40, height: 40)
                    .background(Theme.surface, in: Circle())
                    .overlay(Circle().stroke(Theme.hairline, lineWidth: 0.8))
            }
            Spacer()
            Text(person.name)
                .font(Theme.fontHeadline)
                .foregroundStyle(Theme.textPrimary)
            Spacer()
            Menu {
                Button {
                    showEdit = true
                } label: {
                    Label("编辑", systemImage: "pencil")
                }
                Button(role: .destructive) {
                    showDeleteConfirmation = true
                } label: {
                    Label("删除", systemImage: "trash")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .frame(width: 40, height: 40)
                    .background(Theme.surface, in: Circle())
                    .overlay(Circle().stroke(Theme.hairline, lineWidth: 0.8))
            }
        }
        .padding(.horizontal, Theme.spacing)
        .navigationDestination(isPresented: $showEdit) {
            PersonEditView(personID: person.id)
        }
    }

    // MARK: - Hero（圆形彩色头像 + 姓名 + 副标题）

    private func hero(_ person: Person) -> some View {
        VStack(spacing: 10) {
            avatar(person)
                .frame(width: 116, height: 116)
            Text(person.name)
                .font(.system(size: 24, weight: .bold))
                .foregroundStyle(Theme.textPrimary)
            Text(heroSubtitle(person))
                .font(Theme.fontBody)
                .foregroundStyle(Theme.textSecondary)
        }
        .padding(.top, 18)
    }

    @ViewBuilder
    private func avatar(_ person: Person) -> some View {
        if let data = person.avatarData, let ui = UIImage(data: data) {
            Image(uiImage: ui)
                .resizable()
                .scaledToFill()
                .clipShape(Circle())
        } else {
            Circle()
                .fill(avatarColor(for: person).gradient)
                .overlay(
                    Text(String(person.name.first ?? "?"))
                        .font(.system(size: 36, weight: .bold))
                        .foregroundStyle(.white)
                )
        }
    }

    private func heroSubtitle(_ person: Person) -> String {
        let role = person.role?.nonEmpty ?? "联系人"
        let region = person.region?.nonEmpty ?? ""
        let count = person.images.count
        let countPart = "已归并 \(count) 张合影"
        if !region.isEmpty {
            return "\(role) · \(region)\n\(countPart)"
        }
        return "\(role)\n\(countPart)"
    }

    private func avatarColor(for person: Person) -> Color {
        if let first = person.tags.first {
            return Color(hex: first.colorHex)
        }
        return AvatarPalette.color(for: person.name)
    }

    // MARK: - 统计卡（合影 / 视频 / 通话）

    private func statsCard(_ person: Person) -> some View {
        HStack(spacing: 0) {
            statItem(count: person.images.count, label: "合影")
            Divider().frame(height: 32)
            statItem(count: videoCount(for: person), label: "视频")
            Divider().frame(height: 32)
            statItem(count: callCount(for: person), label: "通话")
        }
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Theme.hairline, lineWidth: 0.8)
        )
        .padding(.horizontal, Theme.spacing)
    }

    private func statItem(count: Int, label: String) -> some View {
        VStack(spacing: 4) {
            Text("\(count)")
                .font(.system(size: 22, weight: .bold))
                .foregroundStyle(Theme.textPrimary)
            Text(label)
                .font(Theme.fontCaption)
                .foregroundStyle(Theme.textSecondary)
        }
        .frame(maxWidth: .infinity)
    }

    /// 视频数：当前用「moments 中标记渠道含视频」的数量；无源时回退 0。
    private func videoCount(for person: Person) -> Int {
        person.moments.filter { $0.channel.contains("视频") }.count
    }

    /// 通话数：当前用「moments 中标记渠道含通话」的数量；无源时回退 0。
    private func callCount(for person: Person) -> Int {
        person.moments.filter { $0.channel.contains("通话") }.count
    }

    // MARK: - 关系标签

    private func tagSection(_ person: Person) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("关系标签")
                .font(Theme.fontHeadline)
                .foregroundStyle(Theme.textPrimary)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Array(person.tags), id: \.id) { tag in
                        let color = Color(hex: tag.colorHex)
                        Text(tag.name)
                            .font(Theme.fontCaption)
                            .foregroundStyle(color)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(color.opacity(0.12), in: Capsule())
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Theme.spacing)
    }

    // MARK: - 最近合影

    private func recentSection(_ person: Person) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("最近合影")
                .font(Theme.fontHeadline)
                .foregroundStyle(Theme.textPrimary)
                .padding(.horizontal, Theme.spacing)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(Array(person.images.prefix(12)), id: \.id) { image in
                        if let ui = UIImage(data: image.imageData) {
                            Image(uiImage: ui)
                                .resizable()
                                .scaledToFill()
                                .frame(width: 120, height: 120)
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        } else {
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(Theme.quietSurface)
                                .frame(width: 120, height: 120)
                        }
                    }
                }
                .padding(.horizontal, Theme.spacing)
            }
        }
    }

    // MARK: - 底部 CTA「问 AI 关于 XX」

    private func askAICTA(_ person: Person) -> some View {
        VStack(spacing: 0) {
            Button {
                // TODO: 创建/打开以该人脉为题的对话
            } label: {
                Text("问 AI 关于\(person.name)")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 52)
                    .background(Theme.accentGradient, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, Theme.spacing)
        .padding(.top, 10)
        .padding(.bottom, 12)
        .background(Theme.background)
    }
}

#Preview {
    NavigationStack {
        PersonHomeDetailView(personID: Person.preview().id)
            .modelContainer(.preview)
    }
}

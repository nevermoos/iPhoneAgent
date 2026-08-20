import SwiftUI
import SwiftData
import PhotosUI

/// 手动建卡：自由添加人物、标签、关键时刻。
///
/// 设计稿「添加人脉 → 手动建卡」：与 `PersonEditView` 复用同一套表单风格，
/// 提交后新建 `Person` 并可选填首条「关键瞬间」。
struct ManualPersonAddView: View {

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(RelateoEnvironment.self) private var appEnvironment

    // MARK: - 表单状态

    @State private var name = ""
    @State private var nickname = ""
    @State private var role = ""
    @State private var region = ""
    @State private var signature = ""
    @State private var remark = ""
    @State private var bio = ""
    @State private var momentTitle = ""
    @State private var momentChannel = ""

    @State private var selectedTagNames: Set<String> = []
    @State private var avatarItem: PhotosPickerItem?
    @State private var avatarData: Data?

    @State private var showingTagEditor = false
    @State private var newTagName = ""
    @State private var saved = false

    /// 库内已有标签（去重显示）。
    @Query private var allTags: [Tag]

    private var canSave: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        Form {
            Section("基本信息") {
                    PhotosPicker(selection: $avatarItem, matching: .images) {
                        HStack(spacing: 14) {
                            AvatarView(data: avatarData, name: name.isEmpty ? "?" : name)
                                .frame(width: 56, height: 56)
                            Text(name.isEmpty ? "添加头像（可选）" : "更换头像")
                                .font(.appBody)
                                .foregroundStyle(.appTextSecondary)
                        }
                    }
                    .onChange(of: avatarItem) { _, item in
                        Task {
                            if let data = try? await item?.loadTransferable(type: Data.self) {
                                avatarData = data
                            }
                        }
                    }

                    TextField("姓名 *", text: $name)
                    TextField("昵称 / 微信名（可选）", text: $nickname)
                    TextField("身份 / 职业（如 产品设计师）", text: $role)
                    TextField("地区（如 北京 朝阳）", text: $region)
                    TextField("个性签名（可选）", text: $signature)
                }

                Section("标签") {
                    if allTags.isEmpty {
                        Text("暂无标签，点右上角「+」新建")
                            .font(.appCaption)
                            .foregroundStyle(.appTextTertiary)
                    } else {
                        TagPicker(selected: $selectedTagNames, tags: allTags)
                    }
                }

                Section("关键瞬间（可选）") {
                    TextField("如：一起参加设计周", text: $momentTitle)
                    TextField("渠道 / 地点（如 上海）", text: $momentChannel)
                }

                Section("简介与备注") {
                    TextField("一句话简介（如 多年老友）", text: $bio, axis: .vertical)
                        .lineLimit(2...4)
                    TextField("对这个人的印象…", text: $remark, axis: .vertical)
                        .lineLimit(3...6)
                }

                Section {
                    Button {
                        save()
                    } label: {
                        Text(saved ? "已创建" : "创建人脉")
                            .font(.appHeadline)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.appPrimary)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                    .disabled(!canSave || saved)
                } footer: {
                    Text("所有数据仅保存在本机，不上传云端。")
                        .font(.appCaption)
                        .foregroundStyle(.appTextTertiary)
                }
            }
            .navigationTitle("手动建卡")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        showingTagEditor = true
                    } label: {
                        Image(systemName: "plus")
                    }
                }
            }
            .sheet(isPresented: $showingTagEditor) {
                NewTagSheet(newTagName: $newTagName) { tagName in
                    if !tagName.trimmed.isEmpty {
                        selectedTagNames.insert(tagName.trimmed)
                    }
                }
            }
    }

    // MARK: - 保存

    private func save() {
        guard canSave else { return }
        let person = Person(
            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            nickname: nickname.isEmpty ? nil : nickname,
            role: role.isEmpty ? nil : role,
            remark: remark.isEmpty ? nil : remark,
            region: region.isEmpty ? nil : region,
            signature: signature.isEmpty ? nil : signature,
            bio: bio.isEmpty ? nil : bio,
            avatarData: avatarData,
            sourceType: .manual
        )

        // 绑定标签（复用已有 Tag 或按需创建）
        var boundTags: [Tag] = []
        for tagName in selectedTagNames {
            if let existing = allTags.first(where: { $0.name == tagName }) {
                boundTags.append(existing)
            } else {
                boundTags.append(Tag(name: tagName))
            }
        }
        person.tags = boundTags

        // 关键瞬间
        let trimmedMoment = momentTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedMoment.isEmpty {
            let moment = PersonMoment(
                title: trimmedMoment,
                channel: momentChannel.trimmingCharacters(in: .whitespacesAndNewlines)
            )
            person.moments = [moment]
        }

        modelContext.insert(person)
        try? modelContext.save()
        Haptics.notify(.success)
        saved = true
        // 延迟 dismiss 让「已创建」状态可见
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            dismiss()
        }
    }
}

/// 标签多选器（横向流式排列）。
private struct TagPicker: View {
    @Binding var selected: Set<String>
    let tags: [Tag]

    var body: some View {
        RelateoFlowLayout(spacing: 8) {
            ForEach(tags) { tag in
                let color = Color(hex: tag.colorHex)
                let isOn = selected.contains(tag.name)
                Button {
                    Haptics.impact(.light)
                    if isOn {
                        selected.remove(tag.name)
                    } else {
                        selected.insert(tag.name)
                    }
                } label: {
                    Text(tag.name)
                        .font(.appCaption)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(isOn ? color.opacity(0.18) : Color.fillSecondary)
                        .foregroundStyle(isOn ? color : .appTextSecondary)
                        .clipShape(Capsule())
                        .overlay(
                            Capsule().strokeBorder(isOn ? color.opacity(0.5) : .clear, lineWidth: 1)
                        )
                }
                .buttonStyle(.plain)
            }
        }
    }
}

/// 新建标签弹窗（手动建卡时创建自定义标签）。
private struct NewTagSheet: View {
    @Binding var newTagName: String
    let onAdd: (String) -> Void
    @Environment(\.dismiss) private var dismiss

    /// 预设候选标签。
    private let presets = ["家人", "朋友", "同事", "大学同学", "客户", "合作伙伴", "老师", "老乡"]

    var body: some View {
        NavigationStack {
            Form {
                Section("快速选择") {
                    RelateoFlowLayout(spacing: 8) {
                        ForEach(presets, id: \.self) { preset in
                            Button {
                                onAdd(preset)
                                dismiss()
                            } label: {
                                Text(preset)
                                    .font(.appCaption)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(Color.fillSecondary)
                                    .foregroundStyle(.appTextPrimary)
                                    .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                Section("自定义标签名") {
                    TextField("标签名", text: $newTagName)
                        .textInputAutocapitalization(.never)
                    Button("添加") {
                        onAdd(newTagName)
                        newTagName = ""
                        dismiss()
                    }
                    .disabled(newTagName.trimmed.isEmpty)
                }
            }
            .navigationTitle("新建标签")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium])
    }
}

/// 简易流式布局（自适应换行）。
struct RelateoFlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > maxWidth {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: maxWidth == .infinity ? x : maxWidth, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let maxWidth = bounds.width
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > bounds.minX, x + size.width > bounds.minX + maxWidth {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

#Preview {
    ManualPersonAddView()
        .modelContainer(for: [Person.self, Tag.self, PersonImage.self, PersonMoment.self, SourceMeta.self], inMemory: true)
        .environment(RelateoEnvironment())
}

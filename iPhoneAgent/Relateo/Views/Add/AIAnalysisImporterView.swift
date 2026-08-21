import SwiftUI
import SwiftData
import PhotosUI

/// AI 智能补全：从截图与自由文本中提取人物信息，AI 自动补全字段。
///
/// 设计稿「添加人脉 → AI 智能补全」：
/// 1. 粘贴一段介绍 / 微信聊天记录 / 名片文本，或选择一张截图（本地 OCR 识别）；
/// 2. 端侧启发式 + `AIService` 抽取姓名 / 身份 / 地区 / 标签 / 关键瞬间；
/// 3. 生成可编辑的「补全预览」表单，确认后入库。
struct AIAnalysisImporterView: View {

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(RelateoEnvironment.self) private var appEnvironment

    // MARK: - 状态

    @State private var rawText = ""
    @State private var pickedItem: PhotosPickerItem?
    @State private var pickedImage: UIImage?

    @State private var analyzing = false
    @State private var errorMessage: String?
    @State private var result: AIPersonDraft?

    /// 表单字段（由 AI 填充后可编辑）。
    @State private var name = ""
    @State private var role = ""
    @State private var region = ""
    @State private var remark = ""
    @State private var suggestedTags: [String] = []
    @State private var selectedTags: Set<String> = []
    @State private var momentTitle = ""
    @State private var saved = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    headerCard

                    if result == nil {
                        inputSection
                    } else {
                        previewSection
                    }

                    if let errorMessage {
                        Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                            .font(.appCaption)
                            .foregroundStyle(.orange)
                            .padding(.horizontal, 4)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 32)
            }
            .background(Color.appBackground)
            .navigationTitle("AI 智能补全")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.hidden, for: .tabBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
            }
        }
    }

    // MARK: - 头部说明卡

    private var headerCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("从截图与对话提取信息，AI 自动补全字段", systemImage: "sparkles")
                .font(.appFootnote)
                .foregroundStyle(.white.opacity(0.9))
            Text("粘贴聊天记录、名片文字或选择截图\n识别完全在设备端完成，不上传")
                .font(.appCaption)
                .foregroundStyle(.white.opacity(0.75))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Color.appPrimary.gradient)
        )
    }

    // MARK: - 输入区

    private var inputSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("原始素材")
                .font(.appHeadline)

            // 截图选择
            PhotosPicker(selection: $pickedItem, matching: .screenshots) {
                HStack(spacing: 12) {
                    Image(systemName: "photo.on.rectangle.angled")
                        .font(.system(size: 20))
                        .foregroundStyle(.appPrimary)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(pickedImage == nil ? "选择聊天 / 主页截图" : "已选截图（点击更换）")
                            .font(.appSubhead)
                            .foregroundStyle(.appTextPrimary)
                        Text("本地 OCR 识别，无需联网")
                            .font(.appCaption)
                            .foregroundStyle(.appTextTertiary)
                    }
                    Spacer()
                    if pickedImage != nil {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                    }
                }
                .padding(14)
                .background(RoundedRectangle(cornerRadius: 16).fill(Color.fillSecondary))
            }
            .buttonStyle(.plain)
            .onChange(of: pickedItem) { _, item in
                Task { await loadPickedImage(item) }
            }

            // 文本输入
            ZStack(alignment: .topLeading) {
                if rawText.isEmpty {
                    Text("或粘贴一段介绍，如：\n「王梓涵，我的大学同学，现在在上海做前端开发，上周推荐了一款 AI 设计工具…」")
                        .font(.appSubhead)
                        .foregroundStyle(.appTextTertiary)
                        .padding(.top, 12)
                        .padding(.leading, 12)
                }
                TextEditor(text: $rawText)
                    .font(.appSubhead)
                    .frame(minHeight: 140)
                    .scrollContentBackground(.hidden)
            }
            .background(RoundedRectangle(cornerRadius: 16).fill(Color.fillSecondary))

            // 解析按钮
            Button {
                Task { await analyze() }
            } label: {
                HStack {
                    if analyzing { ProgressView().tint(.white) }
                    Text(analyzing ? "AI 正在解析…" : "AI 智能解析")
                        .font(.appHeadline)
                    if !analyzing { Image(systemName: "arrow.right") }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
            }
            .buttonStyle(.borderedProminent)
            .tint(.appPrimary)
            .disabled((rawText.trimmed.isEmpty && pickedImage == nil) || analyzing)
        }
        .padding(18)
        .background(RoundedRectangle(cornerRadius: 20).fill(Color.appSurface))
    }

    // MARK: - 补全预览

    private var previewSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Label("补全预览", systemImage: "wand.and.stars")
                    .font(.appHeadline)
                Spacer()
                Button("重新解析") {
                    withAnimation {
                        result = nil
                        suggestedTags = []
                        selectedTags = []
                        momentTitle = ""
                    }
                }
                .font(.appCaption)
                .foregroundStyle(.appPrimary)
            }

            VStack(spacing: 0) {
                fieldRow(title: "姓名", text: $name, placeholder: "未识别到姓名")
                Divider().padding(.leading, 16)
                fieldRow(title: "身份 / 职业", text: $role, placeholder: "如 产品设计师")
                Divider().padding(.leading, 16)
                fieldRow(title: "地区", text: $region, placeholder: "如 北京 朝阳")
                Divider().padding(.leading, 16)
                fieldRow(title: "关键瞬间", text: $momentTitle, placeholder: "如 推荐了 AI 设计工具")
                Divider().padding(.leading, 16)
                fieldRow(title: "备注", text: $remark, placeholder: "补充印象…", multiline: true)
            }
            .background(RoundedRectangle(cornerRadius: 16).fill(Color.fillSecondary))

            if !suggestedTags.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Text("AI 建议标签")
                        .font(.appFootnote)
                        .foregroundStyle(.appTextSecondary)
                    RelateoFlowLayout(spacing: 8) {
                        ForEach(suggestedTags, id: \.self) { tag in
                            let isOn = selectedTags.contains(tag)
                            Button {
                                Haptics.impact(.light)
                                if isOn { selectedTags.remove(tag) } else { selectedTags.insert(tag) }
                            } label: {
                                Text(tag)
                                    .font(.appCaption)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(isOn ? Color.appPrimary.opacity(0.15) : Color.fillSecondary)
                                    .foregroundStyle(isOn ? .appPrimary : .appTextSecondary)
                                    .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            Button {
                save()
            } label: {
                Text(saved ? "已创建" : "确认创建人脉")
                    .font(.appHeadline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
            }
            .buttonStyle(.borderedProminent)
            .tint(.appPrimary)
            .disabled(name.trimmed.isEmpty || saved)
        }
        .padding(18)
        .background(RoundedRectangle(cornerRadius: 20).fill(Color.appSurface))
    }

    private func fieldRow(title: String, text: Binding<String>, placeholder: String, multiline: Bool = false) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(title)
                .font(.appSubhead)
                .foregroundStyle(.appTextSecondary)
                .frame(width: 76, alignment: .leading)
                .padding(.top, 10)
            TextField(placeholder, text: text, axis: multiline ? .vertical : .horizontal)
                .font(.appSubhead)
                .lineLimit(multiline ? 3 : 1)
                .padding(.vertical, 8)
        }
        .padding(.horizontal, 16)
    }

    // MARK: - 解析逻辑

    private func loadPickedImage(_ item: PhotosPickerItem?) async {
        guard let item,
              let data = try? await item.loadTransferable(type: Data.self) else { return }
        pickedImage = UIImage(data: data)
    }

    /// 端侧解析：截图走 OCR + 版式启发；自由文本走词法启发 + AIService 建议标签。
    private func analyze() async {
        analyzing = true
        errorMessage = nil
        defer { analyzing = false }

        var text = rawText.trimmed

        // 1) 截图 OCR
        if let image = pickedImage, let cgImage = ImageUtils.cgImage(from: image) {
            do {
                let lines = try await appEnvironment.ocrService.recognizeText(from: cgImage)
                let ocrText = lines.map(\.text).joined(separator: "\n")
                if !ocrText.isEmpty {
                    text = text.isEmpty ? ocrText : text + "\n" + ocrText
                }
            } catch {
                errorMessage = "截图识别失败，请直接粘贴文字重试"
            }
        }

        guard !text.isEmpty else {
            errorMessage = "请先粘贴文字或选择截图"
            return
        }

        // 2) 启发式抽取（本地、零网络）
        let draft = AIPersonParser.parse(text)

        // 3) AI 服务补充标签建议
        var tags = draft.tags
        let snapshot = PersonSnapshot(name: draft.name, bio: draft.bio, tags: tags, recentContext: text)
        if let aiTags = try? await appEnvironment.aiService.suggestTags(snapshot) {
            for tag in aiTags where !tags.contains(tag) {
                tags.append(tag)
            }
        }

        // 4) 填充表单
        name = draft.name
        role = draft.role
        region = draft.region
        remark = draft.bio
        momentTitle = draft.moment
        suggestedTags = Array(tags.prefix(6))
        selectedTags = Set(tags.prefix(3))
        result = draft
        Haptics.notify(.success)
    }

    // MARK: - 保存

    private func save() {
        let person = Person(
            name: name.trimmed,
            role: role.isEmpty ? nil : role,
            remark: remark.isEmpty ? nil : remark,
            region: region.isEmpty ? nil : region,
            bio: remark.isEmpty ? nil : remark,
            sourceType: .aiImport
        )
        var boundTags: [Tag] = []
        for tagName in selectedTags {
            boundTags.append(Tag(name: tagName))
        }
        person.tags = boundTags

        let trimmedMoment = momentTitle.trimmed
        if !trimmedMoment.isEmpty {
            person.moments = [PersonMoment(title: trimmedMoment, channel: "AI 解析")]
        }
        modelContext.insert(person)
        try? modelContext.save()
        Haptics.notify(.success)
        saved = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { dismiss() }
    }
}

// MARK: - 解析结果模型

/// AI 解析出的候选字段。
struct AIPersonDraft {
    var name: String = ""
    var role: String = ""
    var region: String = ""
    var bio: String = ""
    var tags: [String] = []
    var moment: String = ""
}

/// 端侧启发式解析器：从自由文本中抽取人物字段（无网络依赖）。
///
/// 与 `WeChatScreenshotParser`（依赖 OCR 行位置结构）不同，
/// 这里面向无结构的自由文本，采用规则匹配 + NaturalLanguage 辅助。
enum AIPersonParser {

    /// 职业关键词表。
    private static let roleLexicon: [(term: String, role: String)] = [
        ("产品经理", "产品经理"), ("设计师", "设计师"), ("程序员", "工程师"),
        ("工程师", "工程师"), ("开发", "工程师"), ("前端", "前端工程师"),
        ("后端", "后端工程师"), ("算法", "算法工程师"), ("老师", "教师"),
        ("教师", "教师"), ("医生", "医生"), ("律师", "律师"),
        ("创业", "创始人"), ("CEO", "CEO"), ("投资", "投资人"),
        ("运营", "运营"), ("市场", "市场"), ("销售", "销售"),
        ("HR", "HR"), ("人力", "HR"), ("学生", "学生"), ("摄影", "摄影师")
    ]

    /// 关系关键词 → 标签。
    private static let relationLexicon: [(term: String, tag: String)] = [
        ("大学同学", "大学同学"), ("同学", "同学"), ("同事", "同事"),
        ("前同事", "前同事"), ("朋友", "朋友"), ("家人", "家人"),
        ("客户", "客户"), ("合作伙伴", "合作伙伴"), ("领导", "领导"),
        ("老师", "老师"), ("校友", "校友"), ("老乡", "老乡")
    ]

    /// 常见城市 / 地区词。
    private static let regionLexicon = [
        "北京", "上海", "广州", "深圳", "杭州", "成都", "重庆", "武汉",
        "南京", "西安", "苏州", "天津", "长沙", "郑州", "青岛", "厦门",
        "朝阳", "海淀", "浦东", "南山", "福田"
    ]

    /// 动作事件关键词（用于关键瞬间提取）。
    private static let momentLexicon = ["推荐", "介绍", "一起", "参加", "聊到", "提到", "帮忙", "协助", "合作", "吃饭", "见面"]

    static func parse(_ text: String) -> AIPersonDraft {
        var draft = AIPersonDraft()
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)

        // 1) 姓名：优先「X，我的…」或「叫 / 是 X」句式；否则取首个 2-4 字中文人名。
        if let range = trimmed.range(of: #"([\u{4E00}-\u{9FA5}]{2,4})[，,]"#,
                                     options: .regularExpression) {
            let candidate = String(trimmed[range]).dropLast()
            if candidate.count <= 4 {
                draft.name = String(candidate)
            }
        }
        if draft.name.isEmpty {
            // 「叫XX」「是XX」句式
            for pattern in ["叫([\\u{4E00}-\\u{9FA5}]{2,4})", "是([\\u{4E00}-\\u{9FA5}]{2,4})[，,。]"] {
                if let range = trimmed.range(of: pattern, options: .regularExpression) {
                    let match = String(trimmed[range])
                    let nameCandidate = match.drop { $0 == "叫" || $0 == "是" }
                        .trimmingCharacters(in: CharacterSet(charactersIn: "，,。"))
                    if (2...4).contains(nameCandidate.count) {
                        draft.name = nameCandidate
                        break
                    }
                }
            }
        }

        // 2) 职业
        for entry in roleLexicon where trimmed.contains(entry.term) {
            draft.role = entry.role
            break
        }

        // 3) 地区（城市优先，区县次之）
        for region in regionLexicon where trimmed.contains(region) {
            draft.region = region
            break
        }
        // 「在 + 地区」优先
        if let range = trimmed.range(of: #"在([\u{4E00}-\u{9FA5}]{2,3})"#, options: .regularExpression) {
            let candidate = String(trimmed[range]).dropFirst()
            if regionLexicon.contains(where: { candidate.hasPrefix($0) }) {
                draft.region = String(candidate)
            }
        }

        // 4) 关系标签
        var tags: [String] = []
        for entry in relationLexicon where trimmed.contains(entry.term) {
            if !tags.contains(entry.tag) {
                tags.append(entry.tag)
            }
        }
        draft.tags = tags

        // 5) 关键瞬间：包含动作关键词的句子
        for sentence in trimmed.split(whereSeparator: { "。！？!?；;\n".contains($0) }) {
            let s = String(sentence)
            if momentLexicon.contains(where: { s.contains($0) }) {
                draft.moment = String(s.prefix(30))
                break
            }
        }

        // 6) Bio：截取前两句
        let sentences = trimmed.split(whereSeparator: { "。！？!?；;\n".contains($0) })
        draft.bio = sentences.prefix(2).joined(separator: "。")

        return draft
    }
}

#Preview {
    AIAnalysisImporterView()
        .modelContainer(for: [Person.self, Tag.self, PersonImage.self, PersonMoment.self, SourceMeta.self], inMemory: true)
        .environment(RelateoEnvironment())
}

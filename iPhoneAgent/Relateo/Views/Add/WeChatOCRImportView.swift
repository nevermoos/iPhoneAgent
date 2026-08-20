import SwiftUI
import PhotosUI
import SwiftData

/// 微信截图导入页：选图 → OCR → 版式解析 → 跳转确认表单。
struct WeChatOCRImportView: View {
    @Binding var path: NavigationPath

    @Environment(RelateoEnvironment.self) private var env
    @StateObject private var viewModel = WeChatOCRViewModel()

    var body: some View {
        FullScreenContainer(content: {
            Group {
                switch viewModel.state {
                case .idle:
                    VStack(spacing: Spacing.lg) {
                        PhotosPicker(selection: $viewModel.selectedItem, matching: .images) {
                            Label("选择微信好友主页截图", systemImage: "photo")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.plain)
                        .appPillButton()
                        Text("仅本地识别，不会上传")
                            .appStyle(.caption)
                            .foregroundStyle(Color.appTextSecondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                case .recognizing:
                    LoadingOverlay(isShowing: true, title: "正在识别截图…")
                case .ready(let draft, let rawText):
                    WeChatDraftFormView(draft: draft,
                                        rawText: rawText,
                                        path: $path)
                case .failed:
                    VStack(spacing: Spacing.lg) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 42))
                            .foregroundStyle(Color.appDanger)
                        Text(viewModel.errorMessage ?? "识别失败")
                            .foregroundStyle(Color.appTextPrimary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, Spacing.lg)
                        Button("重新选择") { viewModel.reset() }
                            .padding(Spacing.md)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }, background: .custom(Color.appSurface))
        .immersiveToolbar()
        .navigationTitle("微信截图导入")
        .onChange(of: viewModel.selectedItem) { _, _ in
            Task { await viewModel.importSelectedImage(ocrService: env.ocrService) }
        }
        .relateoErrorAlert(message: $viewModel.errorMessage)
    }
}

/// 微信草稿确认表单：核对字段后写入人脉库。
struct WeChatDraftFormView: View {
    let draft: WeChatProfileDraft
    let rawText: String?
    @Binding var path: NavigationPath

    @Environment(\.modelContext) private var modelContext
    @State private var name: String
    @State private var remark: String
    @State private var region: String
    @State private var signature: String
    @State private var errorMessage: String?

    init(draft: WeChatProfileDraft,
         rawText: String?,
         path: Binding<NavigationPath>) {
        self.draft = draft
        self.rawText = rawText
        _path = path
        _name = State(initialValue: draft.nickname ?? "")
        _remark = State(initialValue: draft.remark ?? "")
        _region = State(initialValue: draft.region ?? "")
        _signature = State(initialValue: draft.signature ?? "")
    }

    var body: some View {
        FullScreenContainer(content: {
            Form {
                Section("微信资料") {
                    TextField("姓名（必填）", text: $name)
                        .textInputAutocapitalization(.never)
                    TextField("备注", text: $remark)
                    TextField("地区", text: $region)
                    TextField("个性签名", text: $signature)
                }
                if let raw = rawText?.nonEmpty {
                    Section("原始识别文本（复核用）") {
                        Text(raw)
                            .appStyle(.caption)
                            .foregroundStyle(Color.appTextSecondary)
                    }
                }
            }
            .scrollContentBackground(.hidden)
        }, horizontalPadding: nil)
        .immersiveToolbar()
        .navigationTitle("确认人脉信息")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button("保存") { commit() }
                    .bold()
            }
        }
        .relateoErrorAlert(message: $errorMessage)
    }

    private func commit() {
        let finalName = name.trimmingCharacters(in: .whitespaces)
        guard !finalName.isEmpty else {
            errorMessage = "姓名不能为空"
            return
        }
        let person = Person(name: finalName,
                            nickname: draft.nickname,
                            remark: remark.nonEmpty,
                            region: region.nonEmpty,
                            signature: signature.nonEmpty,
                            sourceType: .wechatScreenshot)
        let meta = SourceMeta(sourceType: .wechatScreenshot,
                              importedAt: Date(),
                              rawText: rawText)
        person.sourceMeta = meta
        modelContext.insert(person)
        do {
            try modelContext.save()
            Haptics.notify(.success)
            path = NavigationPath()
        } catch {
            errorMessage = RelateoError.persistenceFailed(error).errorDescription
        }
    }
}

#Preview {
    NavigationStack {
        WeChatOCRImportView(path: .constant(NavigationPath()))
            .modelContainer(.preview)
    }
}

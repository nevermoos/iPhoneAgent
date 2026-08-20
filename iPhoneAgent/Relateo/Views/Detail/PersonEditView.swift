import SwiftUI
import SwiftData

/// 人脉编辑页：修改字段、补充经历 / 爱好、增删标签。
struct PersonEditView: View {
    let personID: UUID
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @State private var person: Person?
    @State private var errorMessage: String?

    var body: some View {
        FullScreenContainer(content: {
            Group {
                if let person {
                    EditForm(person: person)
                } else {
                    ProgressView("加载中…")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }, horizontalPadding: nil)
        .immersiveToolbar()
        .navigationTitle("编辑资料")
        .navigationBarTitleDisplayMode(.inline)
        .task { load() }
        .relateoErrorAlert(message: $errorMessage)
    }

    private func load() {
        let descriptor = FetchDescriptor<Person>(predicate: #Predicate { $0.id == personID })
        person = try? modelContext.fetch(descriptor).first
    }

    // MARK: - 编辑表单

    private struct EditForm: View {
        @Bindable var person: Person
        @Environment(\.modelContext) private var modelContext
        @Environment(\.dismiss) private var dismiss

        @State private var showTagEditor = false
        @State private var errorMessage: String?

        var body: some View {
            Form {
                Section("基本信息") {
                    TextField("姓名（必填）", text: $person.name)
                    TextField("微信昵称", text: Binding(
                        get: { person.nickname ?? "" },
                        set: { person.nickname = $0.isEmpty ? nil : $0 }
                    ))
                    TextField("身份 / 职业（如 产品设计师）", text: Binding(
                        get: { person.role ?? "" },
                        set: { person.role = $0.isEmpty ? nil : $0 }
                    ))
                    TextField("备注 / 对外称呼", text: Binding(
                        get: { person.remark ?? "" },
                        set: { person.remark = $0.isEmpty ? nil : $0 }
                    ))
                    TextField("地区", text: Binding(
                        get: { person.region ?? "" },
                        set: { person.region = $0.isEmpty ? nil : $0 }
                    ))
                    TextField("个性签名", text: Binding(
                        get: { person.signature ?? "" },
                        set: { person.signature = $0.isEmpty ? nil : $0 }
                    ))
                }
                Section("补充") {
                    TextField("经历 / 爱好", text: Binding(
                        get: { person.bio ?? "" },
                        set: { person.bio = $0.isEmpty ? nil : $0 }
                    ), axis: .vertical)
                    .lineLimit(3...8)
                }
                Section("标签") {
                    if !person.tags.isEmpty {
                        ForEach(Array(person.tags), id: \.id) { tag in
                            HStack(spacing: Spacing.xs) {
                                Circle()
                                    .fill(Color(hex: tag.colorHex))
                                    .frame(width: 10, height: 10)
                                Text(tag.name)
                                    .foregroundStyle(Color.appTextPrimary)
                                Spacer()
                            }
                        }
                        .onDelete { offsets in
                            withAnimation {
                                person.tags.remove(atOffsets: offsets)
                            }
                        }
                    }
                    Button {
                        showTagEditor = true
                    } label: {
                        Label("添加 / 管理标签", systemImage: "plus")
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完成") { commit() }
                        .bold()
                }
            }
            .sheet(isPresented: $showTagEditor) {
                TagEditorView(person: person)
            }
            .relateoErrorAlert(message: $errorMessage)
        }

        private func commit() {
            guard !person.name.trimmingCharacters(in: .whitespaces).isEmpty else {
                errorMessage = "姓名不能为空"
                return
            }
            person.touch()
            do {
                try modelContext.save()
                Haptics.notify(.success)
                dismiss()
            } catch {
                errorMessage = RelateoError.persistenceFailed(error).errorDescription
            }
        }
    }
}

#Preview {
    NavigationStack {
        PersonEditView(personID: Person.preview().id)
            .modelContainer(.preview)
    }
}

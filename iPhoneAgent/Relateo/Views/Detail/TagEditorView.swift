import SwiftUI
import SwiftData

/// 标签管理弹窗：为某个人脉查找 / 创建 / 移除标签（避免重名）。
struct TagEditorView: View {
    let person: Person
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @State private var newTagName = ""
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("已有标签") {
                    if person.tags.isEmpty {
                        Text("暂无标签")
                            .foregroundStyle(Color.appTextSecondary)
                    }
                    ForEach(Array(person.tags), id: \.id) { tag in
                        HStack(spacing: Spacing.xs) {
                            Circle()
                                .fill(Color(hex: tag.colorHex))
                                .frame(width: 10, height: 10)
                            Text(tag.name)
                                .foregroundStyle(Color.appTextPrimary)
                            Spacer()
                            Button {
                                remove(tag)
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(Color.appDanger)
                            }
                            .accessibilityLabel("移除标签 \(tag.name)")
                        }
                    }
                }
                Section("添加标签") {
                    HStack {
                        TextField("标签名", text: $newTagName)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        Button("添加") { add() }
                            .disabled(newTagName.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .navigationTitle("标签管理")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
            .relateoErrorAlert(message: $errorMessage)
        }
    }

    private func add() {
        let name = newTagName.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        let tag = findOrCreateTag(named: name)
        if !person.tags.contains(where: { $0.id == tag.id }) {
            person.tags.append(tag)
        }
        newTagName = ""
        save()
    }

    private func remove(_ tag: Tag) {
        person.tags.removeAll { $0.id == tag.id }
        save()
    }

    private func save() {
        do {
            try modelContext.save()
            Haptics.selection()
        } catch {
            errorMessage = RelateoError.persistenceFailed(error).errorDescription
        }
    }

    private func findOrCreateTag(named name: String) -> Tag {
        let descriptor = FetchDescriptor<Tag>(predicate: #Predicate { $0.name == name })
        if let existing = try? modelContext.fetch(descriptor).first {
            return existing
        }
        let tag = Tag(name: name)
        modelContext.insert(tag)
        return tag
    }
}

#Preview {
    TagEditorView(person: .preview())
        .modelContainer(.preview)
}

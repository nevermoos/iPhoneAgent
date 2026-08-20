import SwiftUI
import SwiftData

/// 人脉详情视图模型：按 id 载入 `Person`，并提供标签维护与删除。
@MainActor
final class PersonDetailViewModel: ObservableObject {
    let personID: UUID
    @Published var person: Person?
    @Published var errorMessage: String?
    /// 涉及该人脉的对话数（按会话中是否出现其姓名粗略统计）。
    @Published var conversationCount: Int = 0
    /// 与该人脉共享至少一个标签的关联人脉数。
    @Published var associationCount: Int = 0

    init(personID: UUID) {
        self.personID = personID
    }

    /// 从 SwiftData 按 id 载入人脉。
    func load(context: ModelContext) {
        let descriptor = FetchDescriptor<Person>(predicate: #Predicate { $0.id == personID })
        do {
            person = try context.fetch(descriptor).first
        } catch {
            errorMessage = RelateoError.persistenceFailed(error).errorDescription
        }
        computeStats(context: context)
    }

    /// 计算详情页统计：关联人脉（共享标签）与涉及该人名的对话数。
    private func computeStats(context: ModelContext) {
        guard let person else { return }
        let sharedTagIDs = Set(person.tags.map { $0.id })
        let othersDescriptor = FetchDescriptor<Person>(predicate: #Predicate { $0.id != personID })
        let association = ((try? context.fetch(othersDescriptor)) ?? [])
            .filter { other in other.tags.contains { sharedTagIDs.contains($0.id) } }
            .count
        // 人脉库迁移到 iPhoneAgent 后与 iPhoneAgent 的 AI 聊天体系相互独立，
        // 这里不再依赖 relateo 的 ConversationStore，对话数统计置 0。
        associationCount = association
        conversationCount = 0
    }

    /// 查找或创建标签，并关联到当前人脉（避免重名）。
    func addTag(named name: String, context: ModelContext) {
        guard let person, let tag = findOrCreateTag(named: name, context: context) else { return }
        if !person.tags.contains(where: { $0.id == tag.id }) {
            person.tags.append(tag)
        }
        persist(context)
    }

    /// 移除与人脉的标签关联。
    func removeTag(_ tag: Tag, context: ModelContext) {
        guard let person else { return }
        person.tags.removeAll { $0.id == tag.id }
        persist(context)
    }

    /// 删除整个人脉（级联清理 tags / images / sourceMeta）。
    func delete(context: ModelContext) {
        guard let person else { return }
        context.delete(person)
        persist(context)
    }

    // MARK: - 私有

    private func findOrCreateTag(named name: String, context: ModelContext) -> Tag? {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return nil }
        let descriptor = FetchDescriptor<Tag>(predicate: #Predicate { $0.name == trimmed })
        if let existing = try? context.fetch(descriptor).first {
            return existing
        }
        let tag = Tag(name: trimmed)
        context.insert(tag)
        return tag
    }

    private func persist(_ context: ModelContext) {
        do {
            try context.save()
        } catch {
            errorMessage = RelateoError.persistenceFailed(error).errorDescription
        }
    }
}

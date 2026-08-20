import SwiftUI
import SwiftData

/// 通讯录导入视图模型：申请权限、拉取联系人、维护勾选与批量建库。
@MainActor
final class ContactsImportViewModel: ObservableObject {
    /// 加载状态。
    enum State: Equatable {
        case idle
        case requesting
        case loading
        case ready
        case denied
        case failed
    }

    @Published var state: State = .idle
    @Published var contacts: [ContactDraft] = []
    @Published var selectedIDs: Set<String> = []
    @Published var errorMessage: String?

    /// 申请权限并拉取联系人（默认全选）。
    func requestAndFetch(contactsService: ContactsImportService) async {
        state = .requesting
        do {
            let granted = try await contactsService.requestAccess()
            guard granted else {
                state = .denied
                return
            }
            state = .loading
            contacts = try await contactsService.fetchContacts()
            selectedIDs = Set(contacts.map { $0.identifier })
            state = .ready
        } catch {
            errorMessage = RelateoError.contactsAccessFailed.errorDescription
            state = .failed
        }
    }

    /// 切换某联系人的勾选状态。
    func toggle(_ identifier: String) {
        if selectedIDs.contains(identifier) {
            selectedIDs.remove(identifier)
        } else {
            selectedIDs.insert(identifier)
        }
    }

    /// 将勾选的联系人批量写入人脉库。
    func commit(context: ModelContext) {
        for contact in contacts where selectedIDs.contains(contact.identifier) {
            let person = Person(name: contact.fullName,
                                avatarData: contact.avatarData,
                                sourceType: .contacts)
            let meta = SourceMeta(sourceType: .contacts,
                                  sourceIdentifier: contact.identifier,
                                  importedAt: Date())
            person.sourceMeta = meta
            context.insert(person)
        }
        do {
            try context.save()
        } catch {
            errorMessage = RelateoError.persistenceFailed(error).errorDescription
        }
    }
}

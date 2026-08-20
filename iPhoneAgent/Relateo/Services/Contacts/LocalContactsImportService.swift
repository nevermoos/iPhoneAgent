import Contacts

/// 基于 Contacts 框架的本地通讯录读取实现。
///
/// ⚠️ 合规红线：仅读取联系人（姓名 / 电话 / 邮箱 / 头像），
/// 绝不调用任何通话记录、短信、通知或未公开的系统接口。
struct LocalContactsImportService: ContactsImportService {

    func requestAccess() async throws -> Bool {
        try await withCheckedThrowingContinuation { continuation in
            CNContactStore().requestAccess(for: .contacts) { granted, error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume(returning: granted)
                }
            }
        }
    }

    func fetchContacts() async throws -> [ContactDraft] {
        let keys: [CNKeyDescriptor] = [
            CNContactGivenNameKey as CNKeyDescriptor,
            CNContactFamilyNameKey as CNKeyDescriptor,
            CNContactPhoneNumbersKey as CNKeyDescriptor,
            CNContactEmailAddressesKey as CNKeyDescriptor,
            CNContactThumbnailImageDataKey as CNKeyDescriptor,
            CNContactImageDataKey as CNKeyDescriptor
        ]
        let request = CNContactFetchRequest(keysToFetch: keys)
        request.sortOrder = .userDefault

        let store = CNContactStore()
        var drafts: [ContactDraft] = []
        try store.enumerateContacts(with: request) { contact, _ in
            let fullName = [contact.familyName, contact.givenName]
                .filter { !$0.isEmpty }
                .joined()
            let phones = contact.phoneNumbers.map { $0.value.stringValue }
            let emails = contact.emailAddresses.map { $0.value as String }
            let avatar = contact.thumbnailImageData ?? contact.imageData
            let draft = ContactDraft(
                identifier: contact.identifier,
                fullName: fullName.isEmpty ? "（无名联系人）" : fullName,
                phoneNumbers: phones,
                emails: emails,
                avatarData: avatar
            )
            drafts.append(draft)
        }
        return drafts
    }
}

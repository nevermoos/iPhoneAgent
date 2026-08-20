import Foundation

/// 通讯录联系人草稿（不含通话 / 短信，仅公开联系人字段）。
struct ContactDraft: Identifiable {
    let identifier: String
    let fullName: String
    let phoneNumbers: [String]
    let emails: [String]
    let avatarData: Data?

    var id: String { identifier }
}

/// 通讯录导入服务协议（仅读取联系人，绝不触碰通话 / 短信）。
protocol ContactsImportService: Sendable {
    /// 申请通讯录访问权限，返回是否授权。
    func requestAccess() async throws -> Bool
    /// 读取联系人列表。
    func fetchContacts() async throws -> [ContactDraft]
}

// iPhoneAgent · Business Layer
// 消息与对话的持久化模型。

import Foundation

struct Message: Codable, Identifiable, Equatable, Sendable {
    let id: UUID
    let role: ModelRole
    var text: String
    /// 工具调用中间态（用于 UI 展示“正在读取…”）。
    var toolCall: ToolCallInfo?
    let createdAt: Date

    init(id: UUID = UUID(), role: ModelRole, text: String,
         toolCall: ToolCallInfo? = nil, createdAt: Date = Date()) {
        self.id = id
        self.role = role
        self.text = text
        self.toolCall = toolCall
        self.createdAt = createdAt
    }
}

struct ToolCallInfo: Codable, Equatable, Sendable {
    let toolName: String
    var status: ToolStatus
    var summary: String?

    init(toolName: String, status: ToolStatus, summary: String? = nil) {
        self.toolName = toolName
        self.status = status
        self.summary = summary
    }
}

enum ToolStatus: String, Codable, Sendable {
    case running
    case done
    case failed
}

struct Conversation: Codable, Identifiable, Sendable {
    let id: UUID
    var title: String
    let createdAt: Date
    var updatedAt: Date
    var messages: [Message]

    init(id: UUID = UUID(), title: String, createdAt: Date = Date(),
         updatedAt: Date = Date(), messages: [Message] = []) {
        self.id = id
        self.title = title
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.messages = messages
    }
}

// iPhoneAgent · Business Layer
// 消息与对话的持久化模型。

import Foundation

struct Message: Codable, Identifiable, Equatable, Hashable, Sendable {
    let id: UUID
    let role: ModelRole
    var text: String
    /// 工具调用中间态（用于 UI 展示“正在读取…”）。
    var toolCall: ToolCallInfo?
    let createdAt: Date
    /// 附带的图片（JPEG Data）。用户消息可携带图片，用于多模态提问；
    /// 多模态模型（VLM）会把它转成 CIImage 喂给视觉塔，纯文本模型会忽略。
    var images: [Data]

    init(id: UUID = UUID(), role: ModelRole, text: String,
         toolCall: ToolCallInfo? = nil, createdAt: Date = Date(),
         images: [Data] = []) {
        self.id = id
        self.role = role
        self.text = text
        self.toolCall = toolCall
        self.createdAt = createdAt
        self.images = images
    }

    // MARK: - 自定义 Codable：images 字段向后兼容
    // 旧对话存档没有 "images" 键 → 解码为空数组；编码时仅当非空才写入，保持存档简洁。
    private enum CodingKeys: String, CodingKey {
        case id, role, text, toolCall, createdAt, images
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        role = try c.decode(ModelRole.self, forKey: .role)
        text = try c.decode(String.self, forKey: .text)
        toolCall = try c.decodeIfPresent(ToolCallInfo.self, forKey: .toolCall)
        createdAt = try c.decode(Date.self, forKey: .createdAt)
        images = try c.decodeIfPresent([Data].self, forKey: .images) ?? []
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(role, forKey: .role)
        try c.encode(text, forKey: .text)
        try c.encodeIfPresent(toolCall, forKey: .toolCall)
        try c.encode(createdAt, forKey: .createdAt)
        if !images.isEmpty { try c.encode(images, forKey: .images) }
    }
}

struct ToolCallInfo: Codable, Equatable, Hashable, Sendable {
    let toolName: String
    var status: ToolStatus
    var summary: String?

    init(toolName: String, status: ToolStatus, summary: String? = nil) {
        self.toolName = toolName
        self.status = status
        self.summary = summary
    }
}

enum ToolStatus: String, Codable, Equatable, Hashable, Sendable {
    case running
    case done
    case failed
}

struct Conversation: Codable, Identifiable, Equatable, Hashable, Sendable {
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

    /// 用于列表卡片展示的相对日期文案（基于最近更新时间）。
    var relativeDate: String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .short
        return formatter.localizedString(for: updatedAt, relativeTo: Date())
    }

    /// 列表卡片的预览文本：取最后一条非空消息文本，无则用占位符。
    var previewText: String {
        if let last = messages.last, !last.text.isEmpty {
            return last.text
        }
        return "开始新的对话"
    }
}

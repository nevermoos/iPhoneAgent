import Foundation
import SwiftData

/// 「关键瞬间」：描述与某人交互的里程碑事件（如“一起参加设计周”）。
///
/// 与 `PersonImage` 区分：瞬间是结构化文本事件（标题 + 日期 + 来源渠道），
/// 用于详情页时间线与人脉图谱洞察，而非照片资产。
@Model
final class PersonMoment {

    // MARK: - 字段

    /// 事件标题，例如 “一起参加设计周”。
    var title: String

    /// 发生日期。
    var occurredAt: Date

    /// 来源渠道描述，例如 “微信”、“上海”、“线下”。
    var channel: String

    /// 备注（可选）。
    var note: String?

    /// 创建时间。
    var createdAt: Date

    // MARK: - 关系

    /// 所属人脉。
    var person: Person?

    // MARK: - 初始化

    init(title: String,
         occurredAt: Date = .now,
         channel: String = "",
         note: String? = nil,
         createdAt: Date = .now) {
        self.title = title
        self.occurredAt = occurredAt
        self.channel = channel
        self.note = note
        self.createdAt = createdAt
    }
}

import SwiftData
import Foundation

/// 关联图片实体，从属于某个 `Person`（一对多，级联删除）。
@Model
final class PersonImage {
    @Attribute(.unique) var id: UUID
    /// 图片二进制（JPEG/PNG）。
    var imageData: Data
    var createdAt: Date
    var caption: String?

    @Relationship(inverse: \Person.images)
    var person: Person?

    init(id: UUID = UUID(),
         imageData: Data,
         caption: String? = nil,
         person: Person? = nil) {
        self.id = id
        self.imageData = imageData
        self.createdAt = Date()
        self.caption = caption
        self.person = person
    }
}

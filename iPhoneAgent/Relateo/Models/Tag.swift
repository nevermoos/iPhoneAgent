import SwiftData
import Foundation

/// 标签实体，与 `Person` 构成多对多关系。
@Model
final class Tag {
    @Attribute(.unique) var id: UUID
    var name: String
    /// 颜色十六进制字符串，如 `#2F6FED`。
    var colorHex: String

    @Relationship(deleteRule: .nullify, inverse: \Person.tags)
    var persons: [Person]

    init(id: UUID = UUID(),
         name: String,
         colorHex: String = "#2F6FED",
         persons: [Person] = []) {
        self.id = id
        self.name = name
        self.colorHex = colorHex
        self.persons = persons
    }
}

import SwiftData
import Foundation

/// 来源元数据实体，记录人脉的导入来源与原始信息（一对一级联删除）。
@Model
final class SourceMeta {
    @Attribute(.unique) var id: UUID
    var sourceType: SourceType
    /// 来源系统标识，如 `PHAsset.localIdentifier` 或 `CNContact.identifier`。
    var sourceIdentifier: String?
    var importedAt: Date
    /// OCR 原始文本，便于复核或二次解析。
    var rawText: String?

    @Relationship(inverse: \Person.sourceMeta)
    var person: Person?

    init(id: UUID = UUID(),
         sourceType: SourceType,
         sourceIdentifier: String? = nil,
         importedAt: Date = Date(),
         rawText: String? = nil,
         person: Person? = nil) {
        self.id = id
        self.sourceType = sourceType
        self.sourceIdentifier = sourceIdentifier
        self.importedAt = importedAt
        self.rawText = rawText
        self.person = person
    }
}

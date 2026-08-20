import SwiftData
import Foundation

/// 人脉主实体。
///
/// 与 `Tag`（多对多，双向 `.nullify`）、`PersonImage`（一对多级联）、`SourceMeta`（一对一级联）建立关系。
/// 说明：`Tag` 在多人之间共享，故 `tags` 与 `persons` 采用 `.nullify`（删除某人时仅解除引用，不删除共享标签）；
/// `PersonImage`/`SourceMeta` 为某人专有，采用 `.cascade`（删除某人时一并清理）。
@Model
final class Person {
    @Attribute(.unique) var id: UUID
    var name: String
    var nickname: String?
    /// 职业 / 身份（如「产品设计师」），用于卡片副标题。
    var role: String?
    var remark: String?
    var region: String?
    var signature: String?
    var bio: String?
    var createdAt: Date
    var updatedAt: Date
    var avatarData: Data?
    var sourceType: SourceType

    // 注意：inverse 仅在子方（Tag/PersonImage/SourceMeta）显式声明，
    // 父方（Person）侧去掉 inverse 以打破 @Relationship 宏展开的循环引用，
    // SwiftData 会依据子方的 inverse 自动反推关系。
    @Relationship(deleteRule: .nullify)
    var tags: [Tag]

    @Relationship(deleteRule: .cascade)
    var images: [PersonImage]

    @Relationship(deleteRule: .cascade)
    var moments: [PersonMoment]

    @Relationship(deleteRule: .cascade)
    var sourceMeta: SourceMeta?

    init(id: UUID = UUID(),
         name: String,
         nickname: String? = nil,
         role: String? = nil,
         remark: String? = nil,
         region: String? = nil,
         signature: String? = nil,
         bio: String? = nil,
         avatarData: Data? = nil,
         sourceType: SourceType = .photo,
         tags: [Tag] = [],
         images: [PersonImage] = [],
         moments: [PersonMoment] = [],
         sourceMeta: SourceMeta? = nil) {
        self.id = id
        self.name = name
        self.nickname = nickname
        self.role = role
        self.remark = remark
        self.region = region
        self.signature = signature
        self.bio = bio
        self.createdAt = Date()
        self.updatedAt = Date()
        self.avatarData = avatarData
        self.sourceType = sourceType
        self.tags = tags
        self.images = images
        self.moments = moments
        self.sourceMeta = sourceMeta
    }

    /// 刷新更新时间，编辑后调用以标记记录变更。
    func touch() {
        updatedAt = Date()
    }

    /// 仅供 SwiftUI 预览使用的样例实例（不会插入数据库）。
    static func preview() -> Person {
        let person = Person(
            name: "张伟",
            nickname: "Vincent",
            role: "产品经理",
            remark: "前同事",
            region: "广东 深圳",
            signature: "保持热爱，奔赴山海",
            bio: "曾在某大厂担任产品经理，喜欢摄影与登山。",
            sourceType: .contacts
        )
        let tag = Tag(name: "前同事", colorHex: "#2F6FED")
        person.tags = [tag]
        return person
    }
}

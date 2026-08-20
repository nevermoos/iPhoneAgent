import SwiftUI
import SwiftData

/// 人脉库视图模型。
///
/// 说明：由于 `@Query` 在 `ObservableObject` 上为 iOS 18+ 能力，
/// 本项目的 `@Query` 直接声明在 `PersonLibraryView`（View）中；
/// 本 ViewModel 仅负责搜索 / 标签筛选状态与过滤计算。
@MainActor
final class PersonLibraryViewModel: ObservableObject {
    @Published var searchText: String = ""
    @Published var selectedTag: Tag?
    @Published var isGridView: Bool = true
    @Published var errorMessage: String?

    /// 按搜索词（姓名 / 昵称 / 备注 / 签名）与选中标签过滤。
    func filtered(_ people: [Person]) -> [Person] {
        people.filter { person in
            let matchesSearch: Bool = {
                guard !searchText.isBlank else { return true }
                let query = searchText.lowercased()
                if person.name.lowercased().contains(query) { return true }
                if let nickname = person.nickname?.lowercased(), nickname.contains(query) { return true }
                if let remark = person.remark?.lowercased(), remark.contains(query) { return true }
                if let signature = person.signature?.lowercased(), signature.contains(query) { return true }
                return false
            }()
            let matchesTag: Bool = {
                guard let tag = selectedTag else { return true }
                return person.tags.contains { $0.id == tag.id }
            }()
            return matchesSearch && matchesTag
        }
    }

    /// 从人脉集合中收集去重后的全部标签（供筛选条使用）。
    func allTags(from people: [Person]) -> [Tag] {
        var seen = Set<UUID>()
        var result: [Tag] = []
        for person in people {
            for tag in person.tags where seen.insert(tag.id).inserted {
                result.append(tag)
            }
        }
        return result.sorted { $0.name < $1.name }
    }
}

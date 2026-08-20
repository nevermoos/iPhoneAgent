import Foundation
import NaturalLanguage

/// 设备端 AI 分析服务（纯本地，零网络请求）。
///
/// 使用系统 `NaturalLanguage` 框架做关键词 / 命名实体抽取，
/// 结合本地关系词表推断人脉关系类型，并据此生成自然语言总结与维系建议。
/// 全部计算在设备端完成，不上传任何数据，契合产品的本地隐私优先定位。
///
/// 作为 `AIService` 协议的一个本地实现，未来要接入云端能力时，
/// 只需在 `RelateoEnvironment` 中替换为对应的云端实现，上层业务无需改动。
struct LocalAIService: AIService {

    // MARK: - 关系词库（本地启发式）

    /// (触发词, 关系角色)。下标靠前者优先命中（更具体的角色排前面）。
    private let relationshipLexicon: [(term: String, role: String)] = [
        ("领导", "领导"), ("老板", "领导"), ("上司", "领导"),
        ("下属", "下属"), ("徒弟", "下属"),
        ("客户", "客户"), ("甲方", "客户"), ("乙方", "客户"),
        ("合作伙伴", "合作伙伴"), ("合伙人", "合作伙伴"), ("搭档", "合作伙伴"),
        ("同事", "同事"), ("同事故", "同事"), ("组员", "同事"), ("队友", "同事"),
        ("前同事", "前同事"),
        ("朋友", "朋友"), ("闺蜜", "朋友"), ("兄弟", "朋友"), ("哥们", "朋友"), ("死党", "朋友"),
        ("家人", "家人"), ("父母", "家人"), ("爸妈", "家人"), ("家属", "家人"),
        ("老婆", "家人"), ("老公", "家人"), ("妻子", "家人"), ("丈夫", "家人"),
        ("孩子", "家人"), ("儿子", "家人"), ("女儿", "家人"), ("妹妹", "家人"), ("弟弟", "家人"),
        ("同学", "同学"), ("校友", "同学"), ("室友", "同学"),
        ("老师", "老师"), ("导师", "老师"), ("教授", "老师"),
        ("学生", "学生"), ("徒弟", "学生"),
        ("邻居", "邻居"), ("老乡", "老乡"), ("同乡", "老乡")
    ]

    /// 抽取关键词时的停用词（中英文常见虚词与标点类词）。
    private static let stopwords: Set<String> = [
        "我们", "你们", "他们", "自己", "因为", "所以", "但是", "如果", "就是", "这样",
        "怎么", "什么", "现在", "已经", "还是", "不过", "可能", "觉得", "应该", "需要",
        "一直", "一些", "这些", "那些", "这个", "那个", "一个", "可以", "没有", "不是",
        "他们", "这么", "那么", "的话", "进行", "通过", "对于", "以及", "并且",
        "the", "and", "for", "with", "that", "this", "your", "from", "have", "are",
        "was", "you", "our", "their"
    ]

    // MARK: - AIService

    func summarizePerson(_ snapshot: PersonSnapshot) async throws -> String {
        let bio = snapshot.bio ?? ""
        let context = snapshot.recentContext ?? ""
        let keywords = extractKeywords(from: [bio, context, snapshot.tags.joined(separator: " ")]
            .joined(separator: " "))
        let role = inferRole(from: bio + " " + context, tags: snapshot.tags)

        var parts: [String] = []

        var subject = "\(snapshot.name)"
        if let role {
            subject += "是你的人脉中的\(role)"
        } else {
            subject += "是你记录的一位人脉"
        }
        parts.append(subject + "。")

        if !snapshot.tags.isEmpty {
            parts.append("当前标签：\(snapshot.tags.joined(separator: "、"))。")
        }

        if !keywords.isEmpty {
            let listed = keywords.prefix(6).joined(separator: "、")
            parts.append("从资料里提取到的相关关键词：\(listed)。")
        }

        if let bioLine = bio.nonEmpty {
            let trimmed = String(bioLine.prefix(80))
            parts.append("TA 的经历 / 爱好中提到：\(trimmed)。")
        }

        if snapshot.tags.isEmpty {
            parts.append("尚未打标签，建议补充关系标签（如同事 / 朋友），AI 才能给出更精准的维系建议。")
        }

        return parts.joined(separator: "\n")
    }

    func suggestFollowUp(_ snapshot: PersonSnapshot, recentContext: String?) async throws -> String {
        let role = inferRole(from: (snapshot.bio ?? "") + " " + (recentContext ?? ""),
                             tags: snapshot.tags)

        var suggestions: [String] = []

        if let role {
            suggestions.append(contentsOf: suggestionsForRole(role))
        }

        if snapshot.tags.isEmpty {
            suggestions.append("先补充关系标签（同事 / 朋友 / 家人等），AI 才能给出更贴合的维系建议。")
        }
        if (snapshot.bio ?? "").isBlank {
            suggestions.append("记录 TA 的经历或爱好，下次见面会更有的聊。")
        }
        if (recentContext ?? "").isBlank {
            suggestions.append("补一句最近的交集（一次见面、一条消息），便于把握维系节奏。")
        }

        if suggestions.isEmpty {
            suggestions.append("目前信息较完整，保持自然、适度的联系就好。")
        }

        return suggestions.enumerated()
            .map { "\($0 + 1). \($1)" }
            .joined(separator: "\n")
    }

    func suggestTags(_ snapshot: PersonSnapshot) async throws -> [String] {
        let role = inferRole(from: (snapshot.bio ?? "") + " " + (snapshot.recentContext ?? ""),
                             tags: snapshot.tags)

        var candidates: [String] = []
        if let role { candidates.append(role) }

        // 抽取出的关键词里，短词更适合作为标签。
        let keywords = extractKeywords(from: [snapshot.bio ?? "",
                                              snapshot.recentContext ?? "",
                                              snapshot.tags.joined(separator: " ")]
            .joined(separator: " "))
        candidates.append(contentsOf: keywords.filter { $0.count >= 2 && $0.count <= 4 })

        // 去重并剔除人脉已存在的标签（大小写不敏感）。
        var result: [String] = []
        var seen = Set<String>()
        let existing = Set(snapshot.tags.map { $0.lowercased() })
        for candidate in candidates {
            let key = candidate.lowercased()
            if seen.insert(key).inserted && !existing.contains(key) {
                result.append(candidate)
            }
            if result.count >= 5 { break }
        }
        return result
    }

    // MARK: - AIService（通用文本 / 图片）

    var providerKind: AIProviderKind { .onDevice }

    var isAvailable: Bool { true }

    func analyzeText(_ text: String, instruction: String?) async throws -> String {
        let prompt = instruction ?? "请总结以下内容："
        let keywords = extractKeywords(from: text)
        let listed = keywords.prefix(6).joined(separator: "、")
        return "\(prompt)\n\n关键词：\(listed.isEmpty ? "（无）" : listed)\n\n\(String(text.prefix(200)))"
    }

    func analyzeImage(_ imageData: Data, prompt: String) async throws -> String {
        throw RelateoError.aiNotAvailable
    }

    // MARK: - 关系建议

    private func suggestionsForRole(_ role: String) -> [String] {
        switch role {
        case "同事", "前同事":
            return ["可以聊聊最近的项目进展或团队近况，保持工作默契。"]
        case "领导":
            return ["定期同步你的工作成果，在关键节点主动汇报进展。"]
        case "下属":
            return ["关心 TA 的成长与遇到的卡点，适时给予反馈与支持。"]
        case "客户":
            return ["围绕合作事项跟进进展，节日或重要节点主动问候维护关系。"]
        case "合作伙伴":
            return ["围绕共同目标对齐节奏，保持信息同步与信任。"]
        case "朋友":
            return ["从共同兴趣或最近生活近况切入，轻松自然地聊几句。"]
        case "家人":
            return ["多关心 TA 的日常，记得重要日子主动联系。"]
        case "同学", "校友":
            return ["聊聊同窗回忆或近况，重温共同话题。"]
        case "老师", "导师":
            return ["分享你近期的成长与收获，表达感谢与近况。"]
        case "学生":
            return ["了解 TA 的学习进展与困惑，给予鼓励与指导。"]
        case "邻居", "老乡":
            return ["借邻里 / 同乡之便，见面时自然寒暄、互通近况。"]
        default:
            return ["根据你们的关系，找一个小的切口自然地保持联系。"]
        }
    }

    // MARK: - 本地 NLP 辅助

    /// 从文本中抽取内容关键词（含命名实体）。完全在设备端由 `NaturalLanguage` 完成，不上传。
    private func extractKeywords(from text: String) -> [String] {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        let tagger = NLTagger(tagSchemes: [.tokenType, .nameType])
        tagger.string = trimmed

        var candidates: [String] = []
        var seen = Set<String>()

        // 1) 命名实体（人名 / 地名 / 机构），优先保留。
        tagger.enumerateTags(in: trimmed.startIndex..<trimmed.endIndex,
                             unit: NLTokenUnit.word,
                             scheme: NLTagScheme.nameType) { tag, range in
            guard let tag, [.personalName, .placeName, .organizationName].contains(tag) else { return true }
            let token = String(trimmed[range]).trimmingCharacters(in: .whitespacesAndNewlines)
            if token.count >= 2 && !Self.stopwords.contains(token) && seen.insert(token).inserted {
                candidates.append(token)
            }
            return true
        }

        // 2) 普通分词，过滤停用词与过短 / 标点词，作为补充关键词。
        tagger.enumerateTags(in: trimmed.startIndex..<trimmed.endIndex,
                             unit: NLTokenUnit.word,
                             scheme: NLTagScheme.tokenType) { _, range in
            let token = String(trimmed[range]).trimmingCharacters(in: .whitespacesAndNewlines)
            let isSymbol = token.rangeOfCharacter(from: .punctuationCharacters) != nil
                || token.rangeOfCharacter(from: .symbols) != nil
            if token.count >= 2 && !isSymbol && !Self.stopwords.contains(token)
                && seen.insert(token).inserted {
                candidates.append(token)
            }
            return true
        }

        return Array(candidates.prefix(8))
    }

    /// 从文本与既有标签推断关系角色（本地词表启发式）。
    private func inferRole(from text: String, tags: [String]) -> String? {
        let lowerText = text.lowercased()

        // 优先命中用户已打的标签。
        for entry in relationshipLexicon {
            if tags.contains(where: { $0.localizedCaseInsensitiveContains(entry.term) }) {
                return entry.role
            }
        }
        // 其次从资料文本匹配触发词。
        for entry in relationshipLexicon {
            if lowerText.contains(entry.term) {
                return entry.role
            }
        }
        return nil
    }
}

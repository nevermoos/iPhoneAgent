import Foundation

/// 传给 AI 服务的人物快照（脱敏后的结构化信息）。
struct PersonSnapshot: Hashable {
    let name: String
    let bio: String?
    let tags: [String]
    let recentContext: String?
}

/// AI 分析服务协议（设备端本地实现基于 NaturalLanguage；仍可插拔云端能力）。
///
/// 标记为 `Sendable`：所有实现均为无状态服务，跨 `await` 边界传递时
/// 不会引发数据竞争（否则在 Swift 6 严格并发下调用其 `async` 方法会报
/// "sending ... risks causing data races"）。
protocol AIService: Sendable {
    /// 生成人物总结。
    func summarizePerson(_ snapshot: PersonSnapshot) async throws -> String
    /// 生成维系 / 破冰建议。
    func suggestFollowUp(_ snapshot: PersonSnapshot, recentContext: String?) async throws -> String

    /// 基于资料推断可添加的关系标签建议（设备端本地推断）。
    func suggestTags(_ snapshot: PersonSnapshot) async throws -> [String]

    /// 提供方类型（设备端 / 通义千问云端 / 本地 Qwen）。
    var providerKind: AIProviderKind { get }

    /// 当前是否可用（例如云端需 API Key、设备端需系统模型可用）。
    var isAvailable: Bool { get }

    /// 通用文本分析：对一段文本按指令进行分析 / 总结。
    func analyzeText(_ text: String, instruction: String?) async throws -> String

    /// 图片（多模态）分析：对一张图片按提示词进行分析。
    func analyzeImage(_ imageData: Data, prompt: String) async throws -> String
}

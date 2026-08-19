// iPhoneAgent · Model Layer
// 本地模型引擎的可插拔抽象：可切换 GemmaMLXEngine / AppleOnDeviceEngine；
// 应用不再提供演示引擎，未配置时由调用方决定如何提示用户。

import Foundation

/// 模型消息角色，复用于业务层与模型层。
enum ModelRole: String, Codable, Equatable, Hashable, Sendable {
    case system, user, assistant, tool
}

/// 传给模型的单条消息。
struct ModelMessage: Codable, Sendable {
    let role: ModelRole
    let content: String
    /// role == .tool 时标注来源工具名，便于引擎组织结论。
    var toolName: String?

    init(role: ModelRole, content: String, toolName: String? = nil) {
        self.role = role
        self.content = content
        self.toolName = toolName
    }
}

/// 流式生成的增量单元。
enum ModelChunk: Sendable {
    case text(String)
    case done
}

/// 生成配置。
struct ModelConfig: Sendable {
    var maxTokens: Int = 512
    var temperature: Float = 0.7
    /// Gemma 权重目录；Mock 引擎忽略。
    var weightsPath: String?

    init(maxTokens: Int = 512, temperature: Float = 0.7, weightsPath: String? = nil) {
        self.maxTokens = maxTokens
        self.temperature = temperature
        self.weightsPath = weightsPath
    }
}

/// 本地文本生成引擎协议。所有实现必须 Sendable（跨 actor 传递）。
protocol LocalModelEngine: Sendable {
    var id: String { get }
    var displayName: String { get }
    func isReady() async -> Bool
    func load() async throws
    func generate(messages: [ModelMessage], config: ModelConfig) -> AsyncThrowingStream<ModelChunk, Error>
}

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
    /// 附带的图片（JPEG Data）。多模态（VLM）推理时由引擎转成 CIImage 喂给视觉塔；
    /// 纯文本模型会忽略此字段。默认空。
    var images: [Data]

    init(role: ModelRole, content: String, toolName: String? = nil, images: [Data] = []) {
        self.role = role
        self.content = content
        self.toolName = toolName
        self.images = images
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
    /// 是否启用「思考模式」开关（默认关闭）。
    ///
    /// 语义：无论本开关是否开启，**最终输出都不会包含思考过程**——流式生成时
    /// 引擎会过滤掉 `<think>...</think>` 区块，UI 直接呈现最终答案。
    /// 开关仅控制「是否让模型生成思考内容」：
    /// - false（默认）：对 Qwen 系列在最后一条 user 消息末尾注入 `/no_think` 硬开关，
    ///   让模型尽量不生成 thinking token，节省推理时间与显存。
    /// - true：让模型自由生成 thinking（可能更准确），但 UI 仍不显示 thinking 区块。
    /// 对 Gemma / Llama 等无 thinking 概念的模型，开关仅影响是否注入 `/no_think`
    /// （只对 Qwen 系列注入，其他模型忽略）。
    var enableThinking: Bool = false

    init(maxTokens: Int = 512, temperature: Float = 0.7, weightsPath: String? = nil,
         enableThinking: Bool = false) {
        self.maxTokens = maxTokens
        self.temperature = temperature
        self.weightsPath = weightsPath
        self.enableThinking = enableThinking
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

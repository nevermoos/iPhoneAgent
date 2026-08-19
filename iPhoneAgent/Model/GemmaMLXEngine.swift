// iPhoneAgent · Model Layer
// MLX 本地推理引擎：基于 mlx-swift 生态（ml-explore/mlx-swift-lm）在 Apple 芯片上
// 跑本地 MLX 格式权重（Gemma / Qwen / Llama 等 4-bit 量化模型），流式生成。
//
// ── 接入方式（已写入 project.pbxproj，Xcode 打开即解析）──────────────────────
//   project.pbxproj 已写入 SPM 包引用：
//     • ml-explore/mlx-swift-lm  → 产品 MLXLLM、MLXLMCommon
//     • huggingface/swift-transformers → 产品 Tokenizers（提供本地词元加载器）
//   确认 iPhoneAgent target 已勾选 MLXLLM / MLXLMCommon / Tokenizers 三个 Framework。
//
// ── 本地词元（Tokenizer）加载 ──────────────────────────────────────────────
//   mlx-swift-lm 的 loadContainer 需要一个具体 TokenizerLoader。本文件用
//   swift-transformers 的 AutoTokenizer 实现 SwiftTransformersTokenizerLoader，
//   把本地目录中的 tokenizer.json / tokenizer_config.json 读成词元器并桥接到
//   MLXLMCommon.Tokenizer 协议，无需私有 fork 或额外下载器。
//
// ── 兜底行为 ───────────────────────────────────────────────────────────────
//   当包未链接时，canImport(MLXLLM) 为 false，本文件退化为抛出 engineUnavailable
//   的桩，保证空克隆即可编译运行；包链接后即为真实流式推理。
//
// API 严格对齐当前 mlx-swift-lm（main）：
//   LLMModelFactory.shared.loadContainer(from:using:) → ModelContainer
//   container.prepare(input:) → LMInput
//   container.generate(input:parameters:) → AsyncStream<Generation>
//   switch generation { case .chunk(let text): ... }

import Foundation

#if canImport(MLXLLM) && canImport(MLXLMCommon) && canImport(Tokenizers)
import MLXLLM
import MLXLMCommon
import Tokenizers
#endif

/// 运行时探测 mlx-swift 是否已链接（编译期 canImport 决定，常量）。
var isMLXLinked: Bool {
    #if canImport(MLXLLM) && canImport(MLXLMCommon) && canImport(Tokenizers)
    return true
    #else
    return false
    #endif
}

/// MLX 本地推理引擎。支持任何 MLX 格式模型（Gemma/Qwen/Llama…），
/// 名字保留 GemmaMLXEngine 以兼容既有引用；行为与模型无关。
struct GemmaMLXEngine: LocalModelEngine {
    let id = "gemma-mlx"
    let displayName = "Gemma（MLX 本地）"
    private let weightsPath: String?

    /// weightsPath 为沙盒内模型目录绝对路径；nil 时沿用默认候选。
    init(weightsPath: String? = nil) {
        self.weightsPath = weightsPath
    }

    private func defaultCandidates() -> [URL] {
        let documents = FileManager.default
            .urls(for: .documentDirectory, in: .userDomainMask).first
        return [
            documents?.appendingPathComponent("models", isDirectory: true),
            documents?.appendingPathComponent("gemma", isDirectory: true),
            Bundle.main.url(forResource: "gemma", withExtension: nil, subdirectory: "models")
        ].compactMap { $0 }
    }

    private func resolvedURL() -> URL? {
        // 关键修复：MLX 内部使用 `URL.relativePath` 拼 `for model '.../...'` 这条错误信息，
        // 如果构造的 URL 是相对路径（如 `documents/models/<id>`），`relativePath` 会被截断为
        // `models/<id>`，导致下游读取 config.json 失败而报错形如
        // `Error reading 'config.json' for model 'models/<id>'`。
        // 必须显式构造**绝对 file URL**，并以 isDirectory: true 声明语义。
        if let p = weightsPath, FileManager.default.fileExists(atPath: p) {
            let absPath: String
            if p.hasPrefix("/") {
                absPath = p
            } else {
                // 兜底：极少情况下 weightsPath 传进来是相对路径（如测试代码），用当前工作目录补全。
                absPath = (FileManager.default.currentDirectoryPath as NSString)
                    .appendingPathComponent(p)
            }
            return URL(fileURLWithPath: absPath, isDirectory: true)
        }
        return defaultCandidates().first {
            FileManager.default.fileExists(atPath: $0.path)
        }
    }

    #if canImport(MLXLLM) && canImport(MLXLMCommon) && canImport(Tokenizers)

    func isReady() async -> Bool {
        await MLXRuntimeCache.shared.isLoaded(path: resolvedURL()?.path)
    }

    func load() async throws {
        guard let url = resolvedURL() else {
            throw AgentError.modelLoadFailed(
                "未找到 MLX 权重目录：\(weightsPath ?? "默认候选")"
            )
        }
        try await MLXRuntimeCache.shared.load(at: url)
    }

    func generate(messages: [ModelMessage], config: ModelConfig) -> AsyncThrowingStream<ModelChunk, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let container = try await MLXRuntimeCache.shared.container()
                    let chat = Self.chatMessages(from: messages)

                    let userInput = UserInput(chat: chat)
                    let prepared = try await container.prepare(input: userInput)

                    var parameters = GenerateParameters()
                    parameters.temperature = Float(config.temperature)
                    parameters.topP = 0.9
                    parameters.maxTokens = config.maxTokens

                    let stream = try await container.generate(input: prepared, parameters: parameters)

                    for await generation in stream {
                        if Task.isCancelled { break }
                        switch generation {
                        case .chunk(let text):
                            let piece = String(text)
                            if !piece.isEmpty {
                                continuation.yield(.text(piece))
                            }
                        case .info, .toolCall, .rejectedToolCall:
                            break
                        }
                    }
                    continuation.yield(.done)
                    continuation.finish()
                } catch is CancellationError {
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// 将本工程的 ModelMessage 映射为 MLXLMCommon.Chat.Message。
    static func chatMessages(from messages: [ModelMessage]) -> [Chat.Message] {
        messages.map { m in
            switch m.role {
            case .system:
                return Chat.Message.system(m.content)
            case .user:
                return Chat.Message.user(m.content)
            case .assistant:
                return Chat.Message.assistant(m.content)
            case .tool:
                return Chat.Message.tool(m.content)
            }
        }
    }

    #else
    // 未链接 mlx-swift-lm：桩实现，保证工程可编译。
    func isReady() async -> Bool { false }

    func load() async throws {
        throw AgentError.engineUnavailable(
            "MLX 本地引擎未启用：尚未链接 mlx-swift-lm 包。请在 Xcode 添加 ml-explore/mlx-swift-lm 与 huggingface/swift-transformers，并勾选 MLXLLM / MLXLMCommon / Tokenizers 三个框架。"
        )
    }

    func generate(messages: [ModelMessage], config: ModelConfig) -> AsyncThrowingStream<ModelChunk, Error> {
        AsyncThrowingStream { continuation in
            continuation.finish(throwing: AgentError.engineUnavailable(
                "MLX 本地引擎未启用（未链接 mlx-swift-lm），无法运行本地模型。请在 Xcode 集成后重试。"
            ))
        }
    }
    #endif
}

// MARK: - 本地词元加载器（桥接 swift-transformers → MLXLMCommon）

#if canImport(MLXLLM) && canImport(MLXLMCommon) && canImport(Tokenizers)

/// 用 swift-transformers 的 AutoTokenizer 从本地模型目录加载词元器，
/// 并桥接到 MLXLMCommon.Tokenizer 协议。
private struct SwiftTransformersTokenizerLoader: TokenizerLoader {
    func load(from directory: URL) async throws -> any MLXLMCommon.Tokenizer {
        let base: any Tokenizers.Tokenizer = try await AutoTokenizer.from(modelFolder: directory)
        return TokenizerShim(base: base)
    }
}

/// 把 swift-transformers.Tokenizer 转发给 MLXLMCommon.Tokenizer。
private struct TokenizerShim: MLXLMCommon.Tokenizer {
    let base: any Tokenizers.Tokenizer

    func encode(text: String, addSpecialTokens: Bool) -> [Int] {
        base.encode(text: text, addSpecialTokens: addSpecialTokens)
    }

    func decode(tokenIds: [Int], skipSpecialTokens: Bool) -> String {
        base.decode(tokens: tokenIds, skipSpecialTokens: skipSpecialTokens)
    }

    func convertTokenToId(_ token: String) -> Int? {
        base.convertTokenToId(token)
    }

    func convertIdToToken(_ id: Int) -> String? {
        base.convertIdToToken(id)
    }

    var bosToken: String? { base.bosToken }
    var eosToken: String? { base.eosToken }
    var unknownToken: String? { base.unknownToken }

    func applyChatTemplate(
        messages: [[String: any Sendable]],
        tools: [[String: any Sendable]]?,
        additionalContext: [String: any Sendable]?
    ) throws -> [Int] {
        try base.applyChatTemplate(messages: messages, tools: nil, additionalContext: additionalContext)
    }
}

#endif

// MARK: - 运行时缓存（actor，线程安全）

#if canImport(MLXLLM) && canImport(MLXLMCommon) && canImport(Tokenizers)
/// 持有已加载的 ModelContainer，跨轮次复用，避免每轮重建模型。
private actor MLXRuntimeCache {
    static let shared = MLXRuntimeCache()

    private var heldContainer: ModelContainer?
    private var loadedPath: String?

    func isLoaded(path: String?) -> Bool {
        guard let path else { return false }
        return loadedPath == path && heldContainer != nil
    }

    func load(at url: URL) async throws {
        if let heldContainer, loadedPath == url.path {
            return // 已加载同一路径
        }
        // 关键修复：在调用 MLX 工厂前先在本地对目录做关键文件预检，给上层更友好的错误信息。
        // MLX 内部用 `URL.relativePath` 拼 `for model '...'` 的错误前缀，若目录非法或残缺，
        // 它抛出的 `Error reading 'config.json' for model 'models/<id>'` 不可读。
        // 在此处预检 → 我们能抛「目录中缺少 config.json，请重新下载」之类的清晰引导。
        do {
            try Self.verifyLocalDirectory(url: url)
        } catch {
            throw AgentError.modelLoadFailed("MLX 模型加载失败：\(error.localizedDescription)")
        }
        do {
            let container = try await LLMModelFactory.shared.loadContainer(
                from: url,
                using: SwiftTransformersTokenizerLoader()
            )
            self.heldContainer = container
            self.loadedPath = url.path
        } catch {
            throw AgentError.modelLoadFailed("MLX 模型加载失败：\(error.localizedDescription)")
        }
    }

    /// 校验目录内 MLX 必需的关键文件；任一缺失即抛清晰错误。
    /// 仅依赖 Foundation/FILE API，不会触发 MLX 内部读取，对性能几乎无影响。
    nonisolated private static func verifyLocalDirectory(url: URL) throws {
        let fm = FileManager.default
        guard fm.fileExists(atPath: url.path) else {
            throw NSError(domain: "MLXLocal", code: 1, userInfo: [NSLocalizedDescriptionKey:
                "权重目录不存在：\(url.path)。请重新下载该模型。"])
        }
        let config = url.appendingPathComponent("config.json")
        if !fm.fileExists(atPath: config.path) {
            throw NSError(domain: "MLXLocal", code: 2, userInfo: [NSLocalizedDescriptionKey:
                "目录下缺少 config.json（\(config.path)）。该模型文件不完整，请删除后重新下载。"])
        }
        let tokenizer = url.appendingPathComponent("tokenizer.json")
        let tokenizerConfig = url.appendingPathComponent("tokenizer_config.json")
        let tokenizerModel = url.appendingPathComponent("tokenizer.model")
        if !fm.fileExists(atPath: tokenizer.path)
            && !fm.fileExists(atPath: tokenizerConfig.path)
            && !fm.fileExists(atPath: tokenizerModel.path) {
            throw NSError(domain: "MLXLocal", code: 3, userInfo: [NSLocalizedDescriptionKey:
                "目录下缺少词元文件（tokenizer.json / tokenizer_config.json）。请重新下载该模型。"])
        }
        let contents = (try? fm.contentsOfDirectory(atPath: url.path)) ?? []
        if !contents.contains(where: { $0.hasSuffix(".safetensors") }) {
            throw NSError(domain: "MLXLocal", code: 4, userInfo: [NSLocalizedDescriptionKey:
                "目录下缺少模型权重（*.safetensors）。请重新下载该模型。"])
        }
    }

    func container() async throws -> ModelContainer {
        guard let heldContainer else { throw AgentError.modelNotReady }
        return heldContainer
    }
}
#else
// 未链接 mlx-swift：桩实现，保证工程可编译。
private actor MLXRuntimeCache {
    static let shared = MLXRuntimeCache()
    func isLoaded(path: String?) -> Bool { false }
    func load(at url: URL) async throws {
        throw AgentError.engineUnavailable(
            "MLX 本地引擎未启用：尚未链接 mlx-swift-lm 包。请在 Xcode 添加 ml-explore/mlx-swift-lm 与 huggingface/swift-transformers，并勾选 MLXLLM / MLXLMCommon / Tokenizers 三个框架。"
        )
    }
}
#endif

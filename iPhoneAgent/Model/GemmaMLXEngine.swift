// iPhoneAgent · Model Layer
// MLX 本地推理引擎：基于 mlx-swift 生态（ml-explore/mlx-swift-lm）在 Apple 芯片上
// 跑本地 MLX 格式权重（Gemma / Qwen / Llama 等 4-bit 量化模型），流式生成。
//
// ── 接入方式（需在 Xcode 本地完成，本环境无法验证编译）──────────────────────
//  1) File > Add Package Dependencies… 添加
//     https://github.com/ml-explore/mlx-swift-lm  （版本 ≥ 0.31.6 系列 / main）
//     该包会传递依赖 ml-explore/mlx-swift（提供 MLX）。
//  2) 将 MLXLLM、MLXLMCommon 两个产品勾选到 iPhoneAgent target。
//     （project.pbxproj 已预先写入该 SPM 包引用与产品依赖，见接线说明。）
//  3) 下载一个 MLX 4bit 模型（如 mlx-community/gemma-2-2b-it-4bit）到
//     Documents/models/<id>/ 目录，或用工程内的模型目录页下载。
//
// ── 兜底行为 ──────────────────────────────────────────────────────────────
//  当包未链接时，`canImport(MLXLLM)` 为 false，本文件退化为抛出 engineUnavailable
//  的桩，保证空克隆即可编译运行；包链接后即为真实流式推理。
//
// API 参考 Noema 的 MLXBridge（LLMModelFactory.shared.loadContainer +
// MLXLMCommon.generate + generation.chunk 流式），与 mlx-swift-lm 官方示例一致。

import Foundation

#if canImport(MLXLLM) && canImport(MLXLMCommon)
import MLXLLM
import MLXLMCommon
#endif

/// 运行时探测 mlx-swift 是否已链接（编译期 canImport 决定，常量）。
/// 只检查本引擎直接 import 的两个产品；MLX 由 mlx-swift-lm 传递依赖提供。
var isMLXLinked: Bool {
    #if canImport(MLXLLM) && canImport(MLXLMCommon)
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
        if let p = weightsPath, FileManager.default.fileExists(atPath: p) {
            return URL(fileURLWithPath: p)
        }
        return defaultCandidates().first {
            FileManager.default.fileExists(atPath: $0.path)
        }
    }

    #if canImport(MLXLLM) && canImport(MLXLMCommon)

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
                    let turns = Self.chatTurns(from: messages)

                    var parameters = GenerateParameters()
                    parameters.temperature = Float(config.temperature)
                    parameters.topP = 0.9

                    try await container.perform { (context: ModelContext) in
                        let userInput = UserInput(chat: turns)
                        let input = try await context.processor.prepare(input: userInput)
                        let stream = try MLXLMCommon.generate(
                            input: input,
                            parameters: parameters,
                            context: context
                        )
                        var produced = 0
                        for await generation in stream {
                            if Task.isCancelled { break }
                            if let chunk = generation.chunk {
                                continuation.yield(.text(chunk))
                                produced += 1
                                if produced >= config.maxTokens { break }
                            }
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

    /// 将本工程的 ModelMessage 映射为 MLXLMCommon.ChatTurn。
    static func chatTurns(from messages: [ModelMessage]) -> [ChatTurn] {
        messages.map { m in
            switch m.role {
            case .system:
                return ChatTurn(role: .system, content: m.content)
            case .user:
                return ChatTurn(role: .user, content: m.content)
            case .assistant:
                return ChatTurn(role: .assistant, content: m.content)
            case .tool:
                return ChatTurn(role: .user, content: "工具（\(m.toolName ?? "tool")）返回：\n\(m.content)")
            }
        }
    }

    #else
    // 未链接 mlx-swift-lm：桩实现，保证工程可编译。
    func isReady() async -> Bool { false }

    func load() async throws {
        throw AgentError.engineUnavailable(
            "MLX 本地引擎未启用：尚未链接 mlx-swift-lm 包。请在 Xcode 添加 "
            "https://github.com/ml-explore/mlx-swift-lm 并勾选 MLXLLM/MLXLMCommon。"
        )
    }

    func generate(messages: [ModelMessage], config: ModelConfig) -> AsyncThrowingStream<ModelChunk, Error> {
        AsyncThrowingStream { continuation in
            continuation.finish(throwing: AgentError.engineUnavailable(
                "MLX 本地引擎未启用（未链接 mlx-swift-lm），将回退到演示引擎。"
            ))
        }
    }
    #endif
}

// MARK: - 运行时缓存（actor，线程安全）

#if canImport(MLXLLM) && canImport(MLXLMCommon)
/// 持有已加载的 ModelContainer，跨轮次复用，避免每轮重建模型。
private actor MLXRuntimeCache {
    static let shared = MLXRuntimeCache()

    private var container: ModelContainer?
    private var loadedPath: String?

    func isLoaded(path: String?) -> Bool {
        guard let path else { return false }
        return loadedPath == path && container != nil
    }

    func load(at url: URL) async throws {
        if let container, loadedPath == url.path {
            return // 已加载同一路径
        }
        do {
            let configuration = ModelConfiguration(directory: url)
            let container = try await LLMModelFactory.shared.loadContainer(
                configuration: configuration
            )
            self.container = container
            self.loadedPath = url.path
        } catch {
            throw AgentError.modelLoadFailed("MLX 模型加载失败：\(error.localizedDescription)")
        }
    }

    func container() async throws -> ModelContainer {
        guard let container else { throw AgentError.modelNotReady }
        return container
    }
}
#else
// 未链接 mlx-swift：桩实现，保证工程可编译。
private actor MLXRuntimeCache {
    static let shared = MLXRuntimeCache()
    func isLoaded(path: String?) -> Bool { false }
    func load(at url: URL) async throws {
        throw AgentError.engineUnavailable(
            "MLX 本地引擎未启用：尚未链接 mlx-swift-lm 包。请在 Xcode 添加 "
            "https://github.com/ml-explore/mlx-swift-lm 并勾选 MLXLLM/MLXLMCommon。"
        )
    }
}
#endif

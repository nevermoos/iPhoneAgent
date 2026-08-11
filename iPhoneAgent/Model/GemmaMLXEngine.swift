// iPhoneAgent · Model Layer
// Gemma 本地引擎：基于 MLX Swift 跑本地 Gemma 权重。
//
// 默认（ENABLE_GEMMA_MLX=NO）下编译为“抛出 engineUnavailable 的桩”，
// 保证空克隆即可编译运行。要启用真实推理，需要在 Xcode 中：
//   1) 通过 SPM 添加 MLX Swift 包（github.com/ml-explore/mlx-swift）；
//   2) 在 App target 的 Swift 编译条件中加入 `-D ENABLE_GEMMA_MLX`；
//   3) 将 4-bit / 2-bit 的 Gemma 权重放入 App 沙盒（默认 Documents/gemma/）
//      或主包 models/ 目录，并在下方 load() 中按所选 MLX 版本补全调用。

import Foundation

struct GemmaMLXEngine: LocalModelEngine {
    let id = "gemma-mlx"
    let displayName = "Gemma（MLX 本地）"

    #if ENABLE_GEMMA_MLX
    // 真实 MLX 实现（需按所选 MLX 版本补全）。以下为与 MLXLLM 集成的最小结构示意。
    private var model: Any? = nil

    func isReady() async -> Bool { model != nil }

    func load() async throws {
        let candidates = [
            (FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first?
                .appendingPathComponent("gemma")),
            Bundle.main.url(forResource: "gemma", withExtension: nil, subdirectory: "models")
        ].compactMap { $0 }
        guard let weights = candidates.first(where: { FileManager.default.fileExists(atPath: $0.path) }) else {
            throw AgentError.modelLoadFailed("未找到 Gemma 权重，请放入 Documents/gemma/ 或主包 models/")
        }
        // model = try await MLXLLM.load(weights)  // 伪代码，按实际 API 调整
        throw AgentError.modelLoadFailed("Gemma 权重加载尚未在 ENABLE_GEMMA_MLX=YES 构建中补全 MLX 调用")
    }

    func generate(messages: [ModelMessage], config: ModelConfig) -> AsyncThrowingStream<ModelChunk, Error> {
        AsyncThrowingStream { continuation in
            Task {
                do {
                    // let stream = try await MLXLLM.generate(messages, model)  // 伪代码
                    // for token in stream { continuation.yield(.text(token)) }
                    continuation.yield(.text("（Gemma 真实推理路径待在 ENABLE_GEMMA_MLX=YES 下实现）"))
                    continuation.yield(.done)
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
        }
    }
    #else
    func isReady() async -> Bool { false }

    func load() async throws {
        throw AgentError.engineUnavailable("Gemma 本地引擎未启用（ENABLE_GEMMA_MLX=NO）。当前使用 Mock 引擎。")
    }

    func generate(messages: [ModelMessage], config: ModelConfig) -> AsyncThrowingStream<ModelChunk, Error> {
        AsyncThrowingStream { continuation in
            continuation.finish(throwing: AgentError.engineUnavailable("Gemma 本地引擎未启用（ENABLE_GEMMA_MLX=NO）。当前使用 Mock 引擎。"))
        }
    }
    #endif
}

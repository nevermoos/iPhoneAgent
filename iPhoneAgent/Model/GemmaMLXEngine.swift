// iPhoneAgent · Model Layer
// Gemma 本地引擎：基于 MLX Swift 跑本地 Gemma 权重。
//
// 默认（ENABLE_GEMMA_MLX=NO）下编译为“抛出 engineUnavailable 的桩”，
// 保证空克隆即可编译运行。要启用真实推理，需要在 Xcode 中：
//   1) 通过 SPM 添加 MLX Swift 包（github.com/ml-explore/mlx-swift）；
//   2) 在 App target 的 Swift 编译条件中加入 `-D ENABLE_GEMMA_MLX`；
//   3) 将 4-bit / 2-bit 的 Gemma 权重放入沙盒 Documents/models/<modelId>/（由 ModelManager 管理）；
//      或在下方 defaultCandidates() 指向的默认候选目录，并在 #if 分支补全 MLX 加载调用。

import Foundation

struct GemmaMLXEngine: LocalModelEngine {
    let id = "gemma-mlx"
    let displayName = "Gemma（MLX 本地）"
    private let weightsPath: String?

    /// weightsPath 为沙盒内模型目录绝对路径；nil 时沿用默认候选（兼容既有测试 GemmaMLXEngine()）。
    init(weightsPath: String? = nil) {
        self.weightsPath = weightsPath
    }

    /// 默认权重目录候选（仅当未显式指定 weightsPath 时使用）。
    private func defaultCandidates() -> [URL] {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
        return [
            documents?.appendingPathComponent("models", isDirectory: true),
            documents?.appendingPathComponent("gemma", isDirectory: true),
            Bundle.main.url(forResource: "gemma", withExtension: nil, subdirectory: "models")
        ].compactMap { $0 }
    }

    #if ENABLE_GEMMA_MLX
    // 真实 MLX 实现（需按所选 MLX 版本补全）。以下为与 MLXLLM 集成的最小结构示意。
    private var model: Any? = nil

    func isReady() async -> Bool { model != nil }

    func load() async throws {
        let dir = weightsPath ?? defaultCandidates().first?.path
        guard let d = dir, FileManager.default.fileExists(atPath: d) else {
            throw AgentError.modelLoadFailed("未找到 Gemma 权重目录：\(weightsPath ?? "默认候选")")
        }
        // model = try await MLXLLM.load(URL(fileURLWithPath: d))  // 伪代码，按实际 API 调整
        throw AgentError.modelLoadFailed("Gemma 权重加载尚未在 ENABLE_GEMMA_MLX=YES 构建中补全 MLX 调用")
    }

    func generate(messages: [ModelMessage], config: ModelConfig) -> AsyncThrowingStream<ModelChunk, Error> {
        AsyncThrowingStream { continuation in
            Task {
                do {
                    // 真实推理路径待在 ENABLE_GEMMA_MLX=YES 下实现（使用 self.weightsPath 指向的目录）
                    continuation.yield(.text("（Gemma 真实推理路径待在 ENABLE_GEMMA_MLX=YES 下实现，目标目录：\(self.weightsPath ?? "默认候选")）"))
                    continuation.yield(.done)
                    continuation.finish()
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

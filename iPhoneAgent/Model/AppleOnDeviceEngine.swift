// iPhoneAgent · Model Layer
// Apple Foundation Models 端侧引擎（iOS 26+，零权重、无需子模块）。
// 仅当 SDK 含 FoundationModels 框架时才编译；旧 SDK 下整文件被排除，
// makeAppleOnDeviceEngineIfAvailable() 恒返回 nil，引擎自动回退 Mock。
// 流式实现参考 Noema 的 AFMLLMClient。

import Foundation

/// 运行时可选推理引擎。
enum EngineSelection: String, CaseIterable, Identifiable {
    case apple = "apple"
    case gemma = "gemma"
    case mock = "mock"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .apple: return "Apple 端侧模型（设备内置）"
        case .gemma: return "Gemma 4 本地模型"
        case .mock: return "演示引擎（Mock）"
        }
    }
}

/// 引擎选择的持久化（UserDefaults）。
@MainActor
final class EngineSettings {
    static let shared = EngineSettings()
    private let key = "com.iPhoneAgent.engineSelection"

    var selected: EngineSelection {
        get {
            let raw = UserDefaults.standard.string(forKey: key) ?? ""
            return EngineSelection(rawValue: raw) ?? .apple
        }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: key) }
    }

    /// Apple 端侧模型在当前设备是否可用。
    var appleAvailable: Bool {
        #if canImport(FoundationModels)
        if #available(iOS 26, *) {
            return SystemLanguageModel.default.isAvailable
        }
        #endif
        return false
    }
}

#if canImport(FoundationModels)
import FoundationModels

@available(iOS 26, *)
struct AppleOnDeviceEngine: LocalModelEngine {
    let id = "apple-ondevice"
    let displayName = "Apple 端侧模型"

    func isReady() async -> Bool {
        SystemLanguageModel.default.isAvailable
    }

    func load() async throws {
        guard SystemLanguageModel.default.isAvailable else {
            throw NSError(
                domain: "iPhoneAgent",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "当前设备不支持 Apple 端侧模型，或未开启 Apple Intelligence。"]
            )
        }
    }

    func generate(messages: [ModelMessage], config: ModelConfig) -> AsyncThrowingStream<ModelChunk, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let session = LanguageModelSession(model: SystemLanguageModel.default)
                    let prompt = Self.renderPrompt(messages)
                    let options = GenerationOptions(maximumResponseTokens: config.maxTokens)
                    let stream = session.streamResponse(to: prompt, options: options)
                    for try await snapshot in stream {
                        try Task.checkCancellation()
                        continuation.yield(.text(snapshot.content))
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

    /// 将多轮（含工具结果）压平为带角色前缀的提示词。
    static func renderPrompt(_ messages: [ModelMessage]) -> String {
        messages.map { m in
            let prefix: String
            switch m.role {
            case .system: prefix = "系统"
            case .user: prefix = "用户"
            case .assistant: prefix = "助手"
            case .tool: prefix = "工具" + (m.toolName.map { "（\($0)）" } ?? "")
            }
            return "\(prefix)：\(m.content)"
        }.joined(separator: "\n")
    }
}
#endif

/// 解析可用的 Apple 端侧引擎；不可用（旧系统 / 未开启）时返回 nil。
func makeAppleOnDeviceEngineIfAvailable() -> LocalModelEngine? {
    #if canImport(FoundationModels)
    if #available(iOS 26, *) {
        return SystemLanguageModel.default.isAvailable ? AppleOnDeviceEngine() : nil
    }
    #endif
    return nil
}

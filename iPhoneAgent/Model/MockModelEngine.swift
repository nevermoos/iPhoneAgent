// iPhoneAgent · Model Layer
// 确定性离线回退引擎：依据工具回填的数据生成自然语言结论，逐词流式返回。
// 不读取任何权重 / 设备框架，保证工程开箱可编译、可运行、可测试。

import Foundation

struct MockModelEngine: LocalModelEngine {
    let id = "mock"
    let displayName = "Mock（离线演示引擎）"

    func isReady() async -> Bool { true }

    func load() async throws {
        // 离线引擎无需加载权重。
    }

    func generate(messages: [ModelMessage], config: ModelConfig) -> AsyncThrowingStream<ModelChunk, Error> {
        AsyncThrowingStream { continuation in
            Task {
                let conclusion = Self.conclusion(from: messages)
                // 按空格切词流式返回（保留标点符号）。
                let tokens = conclusion.components(separatedBy: " ").map { $0 + " " }
                for t in tokens {
                    continuation.yield(.text(t))
                }
                continuation.yield(.done)
                continuation.finish()
            }
        }
    }

    // MARK: - 结论生成（确定性）

    static func conclusion(from messages: [ModelMessage]) -> String {
        if let tool = messages.last(where: { $0.role == .tool }) {
            switch tool.toolName {
            case "health": return healthConclusion(tool.content)
            case "photo":  return photoConclusion(tool.content)
            default:
                return "我获取到了工具返回的数据：\(String(tool.content.prefix(80)))… 结合这些信息，我为你做了简要分析，完整结论请在 App 中查看。"
            }
        }
        return "你好，我是你的 iPhone AI 助手。你可以让我分析健康数据（如步数、心率），" +
               "或查找并分析某天的照片（例如“找 6 月 1 日的日落照片”）。所有分析均在本地完成，不会上传你的隐私。"
    }

    static func healthConclusion(_ payload: String) -> String {
        guard let dict = (try? JSONSerialization.jsonObject(with: Data(payload.utf8), options: [])) as? [String: Any] else {
            return "我已读取你的健康数据（详见工具返回），但无法解析为结构化结果。请确认健康权限已开启后重试。"
        }
        let date = dict["date"] as? String ?? "该日期"
        let steps = dict["steps"] as? Double
        let hrAvg = dict["heartRateAvg"] as? Double
        var parts: [String] = []
        if let s = steps { parts.append("步数约 \(Int(s)) 步") }
        if let h = hrAvg { parts.append("平均心率约 \(String(format: "%.1f", h)) bpm") }
        let detail = parts.isEmpty ? "相关数据" : parts.joined(separator: "，")
        let activity = (steps != nil && steps! > 8000) ? "较好" : "适中"
        let heart = (hrAvg != nil && hrAvg! > 90) ? "偏高水平" : "正常范围"
        return "根据 \(date) 的健康数据（\(detail)）：你的活动水平\(activity)，心率处于\(heart)。" +
               "建议保持规律运动、注意作息，如有不适请咨询医生。以上为本地模型基于真实数据的分析结论。"
    }

    static func photoConclusion(_ payload: String) -> String {
        guard let dict = (try? JSONSerialization.jsonObject(with: Data(payload.utf8), options: [])) as? [String: Any],
              let count = dict["count"] as? Int else {
            return "我已检索到你的照片并完成场景分析（详见工具返回），但无法解析为结构化结果。"
        }
        let scenes = (dict["scenes"] as? [[String: Any]] ?? [])
            .prefix(3)
            .compactMap { $0["label"] as? String }
        let sceneText = scenes.isEmpty ? "未识别到明确场景" : scenes.joined(separator: "、")
        let isSunset = sceneText.lowercased().contains("sunset") || sceneText.contains("日落")
        return "我在该日期找到 \(count) 张照片，主要场景为：\(sceneText)。" +
               "从画面来看，这很可能是一组\(isSunset ? "日落 / 黄昏" : "日常")影像。" +
               "本地模型已完成场景分析，更多细节可在 App 中查看。"
    }
}

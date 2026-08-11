// iPhoneAgent · Business Layer · Tools
// 照片工具：检索指定日期照片 → 逐张 Vision 场景分析 → 产出 ToolResult。

import Foundation

final class PhotoTool: AgentTool {
    let name = "photo"
    private let photo: PhotoServicing
    private let vision: VisionServicing

    init(photo: PhotoServicing, vision: VisionServicing) {
        self.photo = photo
        self.vision = vision
    }

    func run(input: ToolInput) -> AsyncThrowingStream<ToolEvent, Error> {
        AsyncThrowingStream { continuation in
            Task {
                do {
                    continuation.yield(.status("正在检索并分析照片…"))
                    guard case .findPhoto(let dateSpec, _) = input.intent else {
                        throw AgentError.invalidArgument("PhotoTool 收到非照片意图")
                    }
                    let date = DateIntervalSpec.date(for: dateSpec)
                    try await photo.requestAuthorization()

                    let assets = try await photo.fetchPhotos(on: date, limit: 10)
                    var scenes: [[String: Any]] = []
                    for asset in assets {
                        let data = try await photo.exportData(asset)
                        let cls = try await vision.classifyScene(imageData: data)
                        if let top = cls.first {
                            scenes.append(["label": top.label, "confidence": top.confidence])
                        }
                    }

                    var payload: [String: Any] = [
                        "tool": "photo",
                        "date": DateIntervalSpec.label(for: dateSpec),
                        "count": assets.count
                    ]
                    payload["scenes"] = scenes

                    let topLabels = scenes.prefix(3).compactMap { $0["label"] as? String }
                    let summary = "找到 \(assets.count) 张照片，主要场景：\(topLabels.joined(separator: "、"))"

                    let result = ToolResult(
                        toolName: "photo",
                        summary: summary,
                        payload: (try? JSONSerialization.data(withJSONObject: payload))
                            .flatMap { String(data: $0, encoding: .utf8) }
                    )
                    continuation.yield(.result(result))
                    continuation.finish()
                } catch {
                    continuation.yield(.status("照片检索 / 分析失败"))
                    continuation.finish(throwing: AgentError.toolExecutionFailed(error.localizedDescription))
                }
            }
        }
    }
}

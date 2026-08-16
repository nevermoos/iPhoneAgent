// iPhoneAgent · Agent Layer · Tools
// 照片检索工具：读取本地相册，并用端侧视觉模型（场景分类 + 文字识别）分析内容。

import Foundation

struct PhotoTool: AgentTool {
    let name = "photo"
    private let photo: PhotoServicing
    private let vision: VisionServicing

    init(photo: PhotoServicing, vision: VisionServicing) {
        self.photo = photo
        self.vision = vision
    }

    func run(input: ToolInput) -> AsyncThrowingStream<ToolEvent, Error> {
        AsyncThrowingStream { continuation in
            guard case let .findPhoto(date, analyze) = input.intent else {
                continuation.finish(throwing: AgentError.invalidArgument("photo 工具不支持该意图"))
                return
            }
            Task {
                do {
                    let interval = date.toInterval()
                    continuation.yield(.status("正在读取相册（\(date.label)）…"))
                    let photos = try await photo.fetchPhotos(in: interval, limit: 60)
                    var payload: [String: Any] = ["range": date.label, "count": photos.count]
                    var summary = "\(date.label) 相册共读取 \(photos.count) 张照片"

                    if analyze {
                        continuation.yield(.status("正在用端侧视觉模型分析照片内容…"))
                        var findings: [String] = []
                        let fmt = DateFormatter()
                        fmt.dateFormat = "MM-dd"
                        for p in photos.prefix(10) {
                            let data = try? await photo.exportData(p)
                            var line = fmt.string(from: p.creationDate)
                            if let data {
                                if let scenes = try? await vision.classifyScene(imageData: data),
                                   let top = scenes.first {
                                    line += " · 场景：\(top.label) \(String(format: "%.0f%%", top.confidence * 100))"
                                }
                                if let texts = try? await vision.recognizeText(imageData: data), !texts.isEmpty {
                                    line += " · 文字：\(texts.prefix(2).joined(separator: ","))"
                                }
                            }
                            findings.append(line)
                        }
                        if !findings.isEmpty {
                            summary += "\n端侧视觉识别（前 10 张）：\n" + findings.joined(separator: "\n")
                        }
                        payload["findings"] = findings
                    }
                    continuation.yield(.result(ToolResult(toolName: name, summary: summary, payload: toolPayloadJSON(payload))))
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
        }
    }
}

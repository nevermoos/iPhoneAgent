// iPhoneAgent · Services Layer
// 图像分析（Vision）：场景/物体分类、OCR 文本识别。
// 将 VNClassificationObservation 包装为 Sendable 的 SceneClassification。

import Foundation
import Vision

struct SceneClassification: Sendable {
    let label: String
    let confidence: Float
}

protocol VisionServicing: Sendable {
    func classifyScene(imageData: Data) async throws -> [SceneClassification]
    func recognizeText(imageData: Data) async throws -> [String]
}

final class VisionService: VisionServicing {
    func classifyScene(imageData: Data) async throws -> [SceneClassification] {
        guard !imageData.isEmpty else {
            throw AgentError.invalidArgument("图像数据为空或无效")
        }
        let handler = VNImageRequestHandler(data: imageData)
        let request = VNClassifyImageRequest()
        try handler.perform([request])
        guard let results = request.results else { return [] }
        return results.prefix(5).map {
            SceneClassification(label: $0.identifier, confidence: $0.confidence)
        }
    }

    func recognizeText(imageData: Data) async throws -> [String] {
        guard !imageData.isEmpty else {
            throw AgentError.invalidArgument("图像数据为空或无效")
        }
        let handler = VNImageRequestHandler(data: imageData)
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["zh-Hans", "en"]
        try handler.perform([request])
        guard let observations = request.results else { return [] }
        return observations.compactMap { $0.topCandidates(1).first?.string }
    }
}

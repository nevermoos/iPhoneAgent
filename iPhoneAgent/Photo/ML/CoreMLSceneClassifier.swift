// CoreMLSceneClassifier.swift
// 基于 Core ML 的场景/物体分类骨架。模型缺失时 init? 返回 nil，由 MLModelProvider 回退到 NullSceneClassifier。
// 真实分类模型（如 MobileNetV2 风格，≤10MB）放入 Bundle 后，按实际输出适配标签映射。

import CoreML
import Vision
import UIKit

struct CoreMLSceneClassifier: SceneClassifier {

    let isAvailable: Bool = true

    private let request: VNCoreMLRequest

    init?(modelName: String) {
        guard let modelURL = Bundle.main.url(forResource: modelName, withExtension: "mlmodelc"),
              let model = try? MLModel(contentsOf: modelURL),
              let vnModel = try? VNCoreMLModel(for: model) else {
            return nil
        }
        let req = VNCoreMLRequest(model: vnModel)
        self.request = req
    }

    func classify(_ image: UIImage) async throws -> [PhotoSceneClassification] {
        guard let cgImage = image.cgImage else { return [] }
        return try await withCheckedThrowingContinuation { continuation in
            let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
            do {
                try handler.perform([request])
                // 许多分类模型输出 dictionaryFeatureValue（标签 -> 概率）。
                if let obs = request.results?.first as? VNCoreMLFeatureValueObservation,
                   let dict = obs.featureValue.dictionaryValue as? [String: NSNumber] {
                    let result: [PhotoSceneClassification] = dict.map { PhotoSceneClassification(label: $0.key, confidence: $0.value.floatValue) }
                    continuation.resume(returning: result)
                } else {
                    continuation.resume(returning: [])
                }
            } catch {
                continuation.resume(throwing: error)
            }
        }
    }
}

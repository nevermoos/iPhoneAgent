// VisionFeatureExtractor.swift
// 基于 Vision 的整图特征指纹提取（VNGenerateImageFeaturePrintRequest）。
// 作为无 CoreML 模型时的兜底，也用于相似/重复检测的特征来源。

import Vision
import UIKit

struct VisionFeatureExtractor: FeatureExtractor {

    func extract(_ image: UIImage) async throws -> FeaturePrint {
        guard let cgImage = image.cgImage else {
            throw NSError(domain: "ML", code: -1, userInfo: [NSLocalizedDescriptionKey: "无法获取 CGImage"])
        }
        return try await withCheckedThrowingContinuation { continuation in
            let request = VNGenerateImageFeaturePrintRequest()
            let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
            do {
                try handler.perform([request])
                if let observation = request.results?.first as? VNFeaturePrintObservation,
                   let fp = FeaturePrint.from(observation.data) {
                    continuation.resume(returning: fp)
                } else {
                    continuation.resume(throwing: NSError(domain: "ML", code: -2,
                        userInfo: [NSLocalizedDescriptionKey: "特征指纹生成失败"]))
                }
            } catch {
                continuation.resume(throwing: error)
            }
        }
    }
}

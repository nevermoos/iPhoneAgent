// VisionFaceRecognizer.swift
// 无 CoreML 人脸模型时的兜底识别。
// 同样使用 FaceAligner 做对齐，保证 fallback 路径与主路径特征质量一致。

import Vision
import UIKit

struct VisionFaceRecognizer: FaceRecognizer {

    let isAvailable: Bool = true

    private let featureExtractor = VisionFeatureExtractor()

    func detectAndEmbed(_ image: UIImage) async throws -> [FaceDetection] {
        guard let cgImage = image.cgImage else {
            throw NSError(domain: "ML", code: -1, userInfo: [NSLocalizedDescriptionKey: "无法获取 CGImage"])
        }

        let alignedFaces = FaceAligner.detectAndAlign(cgImage: cgImage)
        guard !alignedFaces.isEmpty else { return [] }

        var detections: [FaceDetection] = []
        for face in alignedFaces {
            let uiImage = UIImage(cgImage: face.alignedImage)
            let fp = try? await featureExtractor.extract(uiImage)
            let embedding = fp.map { FaceEmbedding($0.vector) } ?? FaceEmbedding([Float](repeating: 0, count: 64))
            detections.append(FaceDetection(boundingBox: face.boundingBox, embedding: embedding))
        }
        return detections
    }
}

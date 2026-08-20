// CoreMLFaceRecognizer.swift
// 基于 Core ML 的人脸识别。
//
// 关键：使用 FaceAligner 做ArcFace 标准 5 点对齐后再送 FaceEmbedding.mlmodel（112×112 输入）。
// 不对齐直接喂模型会导致 embedding 近乎随机，聚类必然不准——这是参考工程能「聚得准」的根本前提。

import CoreML
import Vision
import UIKit

struct CoreMLFaceRecognizer: FaceRecognizer {

    let isAvailable: Bool = true

    private let model: MLModel
    private let request: VNCoreMLRequest

    /// - Parameter modelName: Bundle 内已编译模型名（不含扩展名，如 "FaceEmbedding"）。
    init?(modelName: String) {
        guard let modelURL = Bundle.main.url(forResource: modelName, withExtension: "mlmodelc"),
              let loaded = try? MLModel(contentsOf: modelURL) else {
            return nil
        }
        self.model = loaded
        guard let vnModel = try? VNCoreMLModel(for: loaded) else { return nil }
        let req = VNCoreMLRequest(model: vnModel)
        // 对齐图已是 112×112，scaleFill 即直通。
        req.imageCropAndScaleOption = VNImageCropAndScaleOption.scaleFill
        self.request = req
    }

    func detectAndEmbed(_ image: UIImage) async throws -> [FaceDetection] {
        guard let cgImage = image.cgImage else {
            throw NSError(domain: "ML", code: -1, userInfo: [NSLocalizedDescriptionKey: "无法获取 CGImage"])
        }

        // 1) 检测人脸 + 关键点 + ArcFace 对齐到 112×112
        let alignedFaces = FaceAligner.detectAndAlign(cgImage: cgImage)
        guard !alignedFaces.isEmpty else { return [] }

        var detections: [FaceDetection] = []
        for face in alignedFaces {
            // 2) 对齐图送模型提取 embedding
            let embedding = try await runEmbedding(on: face.alignedImage)
            detections.append(FaceDetection(boundingBox: face.boundingBox, embedding: embedding))
        }
        return detections
    }

    // MARK: - 内部

    private func runEmbedding(on cgImage: CGImage) async throws -> FaceEmbedding {
        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        try handler.perform([request])
        if let obs = request.results?.first as? VNCoreMLFeatureValueObservation,
           let array = obs.featureValue.multiArrayValue {
            // L2 归一化，使余弦相似度 = 点积（与参考工程一致）
            return FaceEmbedding(Self.normalize(Self.toFloats(array)))
        }
        return FaceEmbedding([Float](repeating: 0, count: 64))
    }

    private static func toFloats(_ array: MLMultiArray) -> [Float] {
        let count = array.count
        var result = [Float](repeating: 0, count: count)
        for i in 0..<count {
            result[i] = Float(array[i].doubleValue)
        }
        return result
    }

    private static func normalize(_ v: [Float]) -> [Float] {
        var norm: Float = 0
        for x in v { norm += x * x }
        norm = sqrt(norm)
        guard norm > 0 else { return v }
        return v.map { $0 / norm }
    }
}

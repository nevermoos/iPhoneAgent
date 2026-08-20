// MBFFaceRecognizer.swift
// 用参考工程同款 w600k_mbf 模型（insightface MBF，512 维 ArcFace）提取人脸 embedding。
//
// 与参考工程 GYImageRecognizeFeatureManager.mm 严格对齐：
//   - 输入 MLMultiArray shape (1,1,3,112,112)，CHW 排布，BGR 顺序，归一化到 [0,1]
//   - 输出 MLMultiArray shape (1,1,512,1,1)，按 [0,0,i,0,0] 索引取 512 维向量
//   - 结果做 L2 归一化，使余弦相似度 = 点积（聚类算法依赖此前提）
//
// 人脸对齐由 FaceAligner 提供（已修正为基于人脸框相对坐标的 5 点 + ArcFace 仿射对齐到 112×112）。

import CoreML
import Foundation
import UIKit
import Vision

struct MBFFaceRecognizer: FaceRecognizer {

    let isAvailable: Bool = true

    private let model: MLModel

    init?() {
        let modelURL = Bundle.main.url(forResource: "w600k_mbf", withExtension: "mlmodelc")
        guard let url = modelURL else { return nil }
        guard let loaded = try? MLModel(contentsOf: url) else { return nil }
        self.model = loaded
    }

    func detectAndEmbed(_ image: UIImage) async throws -> [FaceDetection] {
        guard let cgImage = image.cgImage else {
            throw NSError(domain: "ML", code: -1, userInfo: [NSLocalizedDescriptionKey: "无法获取 CGImage"])
        }

        // 1) 检测人脸 + 5 点 + ArcFace 对齐到 112×112（FaceAligner 已修正坐标系）
        let alignedFaces = FaceAligner.detectAndAlign(cgImage: cgImage)
        guard !alignedFaces.isEmpty else { return [] }

        var detections: [FaceDetection] = []
        for face in alignedFaces {
            let embedding = try await runEmbedding(on: face.alignedImage)
            detections.append(FaceDetection(boundingBox: face.boundingBox, embedding: embedding))
        }
        return detections
    }

    // MARK: - 内部

    private func runEmbedding(on cgImage: CGImage) async throws -> FaceEmbedding {
        // 预处理：BGR CHW (1,1,3,112,112) / 255.0，与参考工程 prepareInputData 等价
        guard let input = Self.prepareInput(cgImage: cgImage) else {
            return FaceEmbedding([Float](repeating: 0, count: 512))
        }

        // 预测（Core ML 一次前向；参考工程也走 predictionFromFeatures:error:）
        let featureProvider = try await model.prediction(from: input)
        // 输出名 "516"，shape (1,1,512,1,1)
        guard let out = featureProvider.featureValue(for: "516")?.multiArrayValue else {
            return FaceEmbedding([Float](repeating: 0, count: 512))
        }
        let vec = Self.toFloats(out)
        return FaceEmbedding(Self.l2Normalize(vec))
    }

    /// 把对齐后的 112×112 CGImage 转成 (1,1,3,112,112) MLMultiArray，BGR、除以 255。
    /// 与参考工程 `+[GYFaceImageClusterUtil prepareInputData:]` 逐字节一致。
    private static func prepareInput(cgImage: CGImage) -> MLFeatureProvider? {
        let W = cgImage.width
        let H = cgImage.height
        guard W == 112, H == 112 else { return nil }

        // 先取 RGBA 像素
        let bytesPerRow = W * 4
        var rgba = [UInt8](repeating: 0, count: bytesPerRow * H)
        let cs = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(data: &rgba,
                                 width: W, height: H,
                                 bitsPerComponent: 8, bytesPerRow: bytesPerRow,
                                 space: cs,
                                 bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: W, height: H))

        // 构建 (1,1,3,112,112) Float 数组，通道顺序 BGR
        let totalPixels = W * H  // 12544
        var floats = [Float](repeating: 0, count: 3 * totalPixels)
        let bCh = floats.startIndex                  // 0
        let gCh = bCh + totalPixels                  // 12544
        let rCh = gCh + totalPixels                  // 25088
        let scale: Float = 1.0 / 255.0
        for y in 0..<H {
            for x in 0..<W {
                let p = (y * W + x) * 4
                // RGBA 像素 → BGR CHW
                floats[bCh + y * W + x] = Float(rgba[p + 2]) * scale  // B
                floats[gCh + y * W + x] = Float(rgba[p + 1]) * scale  // G
                floats[rCh + y * W + x] = Float(rgba[p + 0]) * scale  // R
            }
        }

        // 写入 MLMultiArray
        let shape = [1, 1, 3, W, H] as [NSNumber]
        guard let multiArray = try? MLMultiArray(shape: shape, dataType: .float32) else { return nil }
        let ptr = multiArray.dataPointer.bindMemory(to: Float.self, capacity: 3 * totalPixels)
        for i in 0..<(3 * totalPixels) { ptr[i] = floats[i] }

        return try? MLDictionaryFeatureProvider(dictionary: ["input.1": MLFeatureValue(multiArray: multiArray)])
    }

    private static func toFloats(_ array: MLMultiArray) -> [Float] {
        // 参考工程按 [0,0,i,0,0] 取 512 个值；mlmodelc 输出 shape (1,1,512,1,1)
        // MLMultiArray 线性展开后即按此顺序，取前 512 个元素即可。
        let n = min(array.count, 512)
        var result = [Float](repeating: 0, count: 512)
        for i in 0..<n {
            result[i] = Float(array[i].doubleValue)
        }
        return result
    }

    private static func l2Normalize(_ v: [Float]) -> [Float] {
        var norm: Float = 0
        for x in v { norm += x * x }
        norm = sqrt(norm)
        guard norm > 0 else { return v }
        return v.map { $0 / norm }
    }
}

// 兼容老 API：从 mlmodelc 加载（保留旧构造形式以减少调用方改动）
extension MBFFaceRecognizer {
    init?(modelName: String) {
        let modelURL = Bundle.main.url(forResource: modelName, withExtension: "mlmodelc")
        guard let url = modelURL,
              let loaded = try? MLModel(contentsOf: url) else { return nil }
        self.model = loaded
    }
}

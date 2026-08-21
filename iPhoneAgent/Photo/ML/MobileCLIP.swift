// MobileCLIP.swift
// MobileCLIP-S0 的 CoreML 封装：image encoder + text encoder，统一输出 512 维 L2 归一化 embedding。
//
// 模型来源：apple/coreml-mobileclip（HuggingFace，S0 变体）。
//   - image 模型：输入 image (256×256 RGB)，输出 final_emb_1 [1,512] Float32
//   - text 模型：输入 text [1,77] Int32（BPE token ids），输出 final_emb_1 [1,512] Float32
// 两者输出共享同一对比空间，L2 归一化后余弦相似度 = 点积。
//
// 用途：
//   1) 场景分类：预计算 50 个 tag 的 text embedding，与每张照片 image embedding 对比取 top-K。
//   2) 语义搜索：用户输入文本 → text embedding → 与所有照片 image embedding 对比 → top-5。

import CoreML
import UIKit
import Foundation

/// MobileCLIP 512 维 embedding（image 和 text 共用）。
/// 已 L2 归一化，余弦相似度 = 点积。
struct CLIPEmbedding {
    let vector: [Float]

    init(_ vector: [Float]) {
        self.vector = vector
    }

    /// 序列化为 Data（小端 Float 数组），便于 CoreData 存储。
    func toData() -> Data {
        let mutable = vector
        return mutable.withUnsafeBytes { Data($0) }
    }

    /// 从 Data 还原；长度不匹配时返回 nil。
    static func from(_ data: Data) -> CLIPEmbedding? {
        guard data.count % MemoryLayout<Float>.stride == 0 else { return nil }
        let count = data.count / MemoryLayout<Float>.stride
        var floats = [Float](repeating: 0, count: count)
        floats.withUnsafeMutableBytes { ptr in
            _ = data.copyBytes(to: ptr)
        }
        return CLIPEmbedding(floats)
    }

    /// 余弦相似度（已归一化时等价点积），范围 [-1, 1]。
    func cosine(to other: CLIPEmbedding) -> Float {
        guard !vector.isEmpty, vector.count == other.vector.count else { return 0 }
        var dot: Float = 0, na: Float = 0, nb: Float = 0
        for i in 0..<vector.count {
            dot += vector[i] * other.vector[i]
            na += vector[i] * vector[i]
            nb += other.vector[i] * other.vector[i]
        }
        guard na > 0, nb > 0 else { return 0 }
        return dot / (sqrt(na) * sqrt(nb))
    }
}

/// 单张照片的 CLIP embedding 输入（用于语义搜索对比）。
struct CLIPSearchInput {
    let localIdentifier: String
    let embedding: CLIPEmbedding
}

/// MobileCLIP image encoder：UIImage → 512 维 L2 归一化 embedding。
final class MobileCLIPImageEncoder {

    /// CLIP embedding 维度（S0 = 512）。
    static let embeddingDimension = 512

    private let model: MLModel

    /// 从 Bundle 加载 mobileclip_s0_image 模型；缺失返回 nil。
    init?() {
        guard let url = Bundle.main.url(forResource: "mobileclip_s0_image", withExtension: "mlmodelc") else {
            return nil
        }
        guard let loaded = try? MLModel(contentsOf: url) else { return nil }
        self.model = loaded
    }

    /// 提取单张图片的 CLIP embedding。
    /// - Parameter image: 待编码图片（任意尺寸，CoreML 自动 resize 到 256×256）。
    /// - Returns: 512 维 L2 归一化 embedding；失败返回 nil。
    func encode(_ image: UIImage) async -> CLIPEmbedding? {
        // CoreML image 类型输入需要 CVPixelBuffer；用 Vision 风格的 CGImage 转换。
        guard let cgImage = image.cgImage else { return nil }
        guard let pixelBuffer = Self.cgImageToPixelBuffer(cgImage, size: 256) else { return nil }

        do {
            let input = try MLDictionaryFeatureProvider(dictionary: [
                "image": MLFeatureValue(pixelBuffer: pixelBuffer)
            ])
            let output = try await model.prediction(from: input)
            guard let arr = output.featureValue(for: "final_emb_1")?.multiArrayValue else { return nil }
            return Self.parseEmbedding(arr)
        } catch {
            return nil
        }
    }

    // MARK: - 内部

    /// 从 MLMultiArray [1,512] Float32 提取并 L2 归一化向量。
    private static func parseEmbedding(_ array: MLMultiArray) -> CLIPEmbedding? {
        let count = min(array.count, Self.embeddingDimension)
        var vec = [Float](repeating: 0, count: Self.embeddingDimension)
        for i in 0..<count {
            vec[i] = Float(array[i].doubleValue)
        }
        return CLIPEmbedding(Self.l2Normalize(vec))
    }

    /// L2 归一化。
    private static func l2Normalize(_ v: [Float]) -> [Float] {
        var norm: Float = 0
        for x in v { norm += x * x }
        norm = sqrt(norm)
        guard norm > 0 else { return v }
        return v.map { $0 / norm }
    }

    /// CGImage → CVPixelBuffer（kCVPixelFormatType_32BGRA，指定尺寸，无 alpha 通道需求时用 RGB）。
    /// CoreML image 输入期望 32BGRA 或 32ARGB，这里用 32BGRA（与 VNImageRequestHandler 一致）。
    private static func cgImageToPixelBuffer(_ cgImage: CGImage, size: Int) -> CVPixelBuffer? {
        let width = size
        let height = size
        let attrs: [CFString: Any] = [
            kCVPixelBufferCGImageCompatibilityKey: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey: true,
        ]
        var pixelBuffer: CVPixelBuffer?
        let status = CVPixelBufferCreate(
            kCFAllocatorDefault, width, height,
            kCVPixelFormatType_32BGRA, attrs as CFDictionary,
            &pixelBuffer
        )
        guard status == kCVReturnSuccess, let pb = pixelBuffer else { return nil }

        CVPixelBufferLockBaseAddress(pb, [])
        defer { CVPixelBufferUnlockBaseAddress(pb, []) }

        guard let context = CGContext(
            data: CVPixelBufferGetBaseAddress(pb),
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: CVPixelBufferGetBytesPerRow(pb),
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        ) else {
            return nil
        }
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
        return pb
    }
}

/// MobileCLIP text encoder：文本 → 512 维 L2 归一化 embedding。
/// 用 CLIP BPE tokenizer 编码为 [1,77] Int32 token ids，送入 text 模型。
final class MobileCLIPTextEncoder {

    private let model: MLModel
    private let tokenizer: CLIPTokenizer

    /// 从 Bundle 加载 mobileclip_s0_text 模型 + CLIP tokenizer；任一缺失返回 nil。
    init?() {
        guard let url = Bundle.main.url(forResource: "mobileclip_s0_text", withExtension: "mlmodelc") else {
            return nil
        }
        guard let loaded = try? MLModel(contentsOf: url) else { return nil }
        guard let tok = CLIPTokenizer.shared else { return nil }
        self.model = loaded
        self.tokenizer = tok
    }

    /// 编码文本为 512 维 L2 归一化 embedding。
    /// - Parameter text: 待编码文本（任意语言，CLIP BPE 处理）。
    /// - Returns: 512 维 L2 归一化 embedding；失败返回 nil。
    func encode(_ text: String) async -> CLIPEmbedding? {
        guard let tokenArray = tokenizer.encode(text) else { return nil }
        do {
            let input = try MLDictionaryFeatureProvider(dictionary: [
                "text": MLFeatureValue(multiArray: tokenArray)
            ])
            let output = try await model.prediction(from: input)
            guard let arr = output.featureValue(for: "final_emb_1")?.multiArrayValue else { return nil }
            return Self.parseEmbedding(arr)
        } catch {
            return nil
        }
    }

    /// 批量编码多段文本（用于预计算场景 tag embedding）。
    /// - Parameter texts: 文本数组。
    /// - Returns: 对应 embedding 数组；单条失败对应位置为 nil。
    func encodeBatch(_ texts: [String]) async -> [CLIPEmbedding?] {
        var results: [CLIPEmbedding?] = []
        for text in texts {
            let emb = await encode(text)
            results.append(emb)
        }
        return results
    }

    // MARK: - 内部

    private static let embeddingDimension = MobileCLIPImageEncoder.embeddingDimension

    private static func parseEmbedding(_ array: MLMultiArray) -> CLIPEmbedding? {
        let count = min(array.count, embeddingDimension)
        var vec = [Float](repeating: 0, count: embeddingDimension)
        for i in 0..<count {
            vec[i] = Float(array[i].doubleValue)
        }
        return CLIPEmbedding(l2Normalize(vec))
    }

    private static func l2Normalize(_ v: [Float]) -> [Float] {
        var norm: Float = 0
        for x in v { norm += x * x }
        norm = sqrt(norm)
        guard norm > 0 else { return v }
        return v.map { $0 / norm }
    }
}

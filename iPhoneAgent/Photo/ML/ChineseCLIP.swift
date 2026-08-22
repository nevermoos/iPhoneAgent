// ChineseCLIP.swift
// Chinese-CLIP（OFA-Sys/chinese-clip-vit-base-patch16，2 亿中文图文对训练）的 CoreML 封装。
//
// 取代旧的 MobileCLIP（英文 CLIP + 词典桥接）：Chinese-CLIP 的 text encoder 原生支持中文，
// 语义搜索不再需要「中文→英文」翻译，场景标签也直接用中文 prompt 零样本分类。
//
// 模型（脚本 /tmp/cnclip 转换，数值已对齐 torch 原模型）：
//   - chineseclip_vitb16_image.mlpackage：输入 pixel_values [1,3,224,224] Float32
//     （RGB，已按 CLIP mean/std 归一化），输出 image_embeds [1,512]（fp16 计算）。
//   - chineseclip_vitb16_text_int8.mlpackage：输入 input_ids/attention_mask [N,52] Int32
//     （N=1..64 动态 batch），输出 text_embeds [N,512]（fp32 激活 + int8 权重量化；
//     GPU 编译存在兼容问题，固定走 cpuAndNeuralEngine）。
//   - 词表 CLIPVocab/chinese_bert_vocab.txt：BERT WordPiece（21128 tokens）。
//
// 两个塔输出同一对比空间；L2 归一化后余弦相似度 = 点积。
// 注意：与旧 MobileCLIP 的 embedding 空间不兼容，analysisVersion 升级后旧 clipEmbedding 会重算。

import CoreML
import UIKit
import Foundation

/// CLIP 512 维 embedding（image 和 text 共用）。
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

/// Chinese-CLIP 图像编码器：UIImage → 512 维 L2 归一化 embedding。
final class ChineseCLIPImageEncoder {

    /// CLIP embedding 维度。
    static let embeddingDimension = 512
    /// 输入边长（ViT-B/16 @ 224）。
    private static let inputSize = 224

    /// CLIP 标准归一化参数（与转换时验证的预处理一致）。
    private static let mean: [Float] = [0.48145466, 0.4578275, 0.40821073]
    private static let std: [Float] = [0.26862954, 0.26130258, 0.27577711]

    private let model: MLModel

    /// 从 Bundle 加载 chineseclip_vitb16_image 模型；缺失返回 nil。
    init?() {
        guard let url = Bundle.main.url(forResource: "chineseclip_vitb16_image", withExtension: "mlmodelc") else {
            return nil
        }
        // 模拟器的 CoreML 无 MPSGraph 后端，fp16 ML Program 走 GPU 会抛
        // "Espresso compiled without MPSGraph engine"；真机（ANE/GPU）不受影响。
        // 模拟器上强制 CPU 推理，保证测试与开发环境可用。
        let config = MLModelConfiguration()
        #if targetEnvironment(simulator)
        config.computeUnits = .cpuOnly
        #endif
        guard let loaded = try? MLModel(contentsOf: url, configuration: config) else { return nil }
        self.model = loaded
    }

    /// 提取单张图片的 CLIP embedding。
    /// - Parameter image: 待编码图片（任意尺寸，内部缩放到 224×224 并归一化）。
    /// - Returns: 512 维 L2 归一化 embedding；失败返回 nil。
    func encode(_ image: UIImage) async -> CLIPEmbedding? {
        guard let cgImage = image.cgImage else { return nil }
        guard let array = Self.preprocess(cgImage) else { return nil }
        do {
            let input = try MLDictionaryFeatureProvider(dictionary: [
                "pixel_values": MLFeatureValue(multiArray: array)
            ])
            let output = try await model.prediction(from: input)
            guard let arr = output.featureValue(for: "image_embeds")?.multiArrayValue else { return nil }
            return Self.parseEmbedding(arr)
        } catch {
            return nil
        }
    }

    // MARK: - 内部

    /// CGImage → MLMultiArray [1,3,224,224]（RGB、CLIP mean/std 归一化、CHW）。
    private static func preprocess(_ cgImage: CGImage) -> MLMultiArray? {
        let size = inputSize
        guard let context = CGContext(
            data: nil,
            width: size,
            height: size,
            bitsPerComponent: 8,
            bytesPerRow: size * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else { return nil }
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: size, height: size))
        guard let data = context.data else { return nil }

        let pixels = data.bindMemory(to: UInt8.self, capacity: size * size * 4)
        let plane = size * size

        guard let array = try? MLMultiArray(shape: [1, 3, NSNumber(value: size), NSNumber(value: size)], dataType: .float32) else {
            return nil
        }
        let ptr = array.dataPointer.bindMemory(to: Float.self, capacity: array.count)
        for i in 0..<plane {
            // noneSkipLast 无字节序标记：内存序 R,G,B,X。
            let r = Float(pixels[i * 4])
            let g = Float(pixels[i * 4 + 1])
            let b = Float(pixels[i * 4 + 2])
            ptr[i] = (r / 255.0 - mean[0]) / std[0]
            ptr[plane + i] = (g / 255.0 - mean[1]) / std[1]
            ptr[plane * 2 + i] = (b / 255.0 - mean[2]) / std[2]
        }
        return array
    }

    /// 从 MLMultiArray [1,512] 提取并 L2 归一化向量。
    private static func parseEmbedding(_ array: MLMultiArray) -> CLIPEmbedding? {
        let count = min(array.count, Self.embeddingDimension)
        var vec = [Float](repeating: 0, count: Self.embeddingDimension)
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

/// Chinese-CLIP 文本编码器：文本（原生中文）→ 512 维 L2 归一化 embedding。
/// BERT WordPiece 分词为 [N,52] token ids，支持批量编码（场景标签预计算一次批量完成）。
final class ChineseCLIPTextEncoder {

    /// 文本序列长度（Chinese-CLIP 训练上下文 = 52）。
    private static let maxTokens = 52
    /// 批量上限（转换时 RangeDim(1,64)）。
    private static let maxBatch = 64

    private let model: MLModel
    private let tokenizer: BERTWordPieceTokenizer

    /// 从 Bundle 加载 chineseclip_vitb16_text_int8 模型 + 中文词表；任一缺失返回 nil。
    init?() {
        guard let url = Bundle.main.url(forResource: "chineseclip_vitb16_text_int8", withExtension: "mlmodelc") else {
            return nil
        }
        // int8 量化的 constexpr 算子在部分 GPU 上编译失败，固定走 CPU/ANE（文本推理量小，延迟可接受）。
        let config = MLModelConfiguration()
        config.computeUnits = .cpuAndNeuralEngine
        guard let loaded = try? MLModel(contentsOf: url, configuration: config) else { return nil }
        guard let tok = BERTWordPieceTokenizer.fromBundle() else { return nil }
        self.model = loaded
        self.tokenizer = tok
    }

    /// 编码单段文本为 512 维 L2 归一化 embedding。
    func encode(_ text: String) async -> CLIPEmbedding? {
        let batch = await encodeBatch([text])
        return batch.first ?? nil
    }

    /// 批量编码多段文本（一次预测完成；用于搜索多 prompt 融合与场景标签预计算）。
    /// - Returns: 与输入等长的数组；单条失败对应位置为 nil。
    func encodeBatch(_ texts: [String]) async -> [CLIPEmbedding?] {
        guard !texts.isEmpty else { return [] }
        // 分块（模型 batch 上限 64）。
        var results: [CLIPEmbedding?] = []
        var start = 0
        while start < texts.count {
            let chunk = Array(texts[start..<min(start + Self.maxBatch, texts.count)])
            let chunkResults = predict(chunk)
            results.append(contentsOf: chunkResults)
            start += Self.maxBatch
        }
        return results
    }

    /// 同步批量编码（少量文本、初始化阶段使用；CoreML prediction 本身阻塞当前线程）。
    func encodeBatchSync(_ texts: [String]) -> [CLIPEmbedding?] {
        guard !texts.isEmpty else { return [] }
        var results: [CLIPEmbedding?] = []
        var start = 0
        while start < texts.count {
            let chunk = Array(texts[start..<min(start + Self.maxBatch, texts.count)])
            results.append(contentsOf: predict(chunk))
            start += Self.maxBatch
        }
        return results
    }

    // MARK: - 内部

    private func predict(_ texts: [String]) -> [CLIPEmbedding?] {
        let n = texts.count
        guard let idsArray = try? MLMultiArray(shape: [NSNumber(value: n), NSNumber(value: Self.maxTokens)], dataType: .int32),
              let maskArray = try? MLMultiArray(shape: [NSNumber(value: n), NSNumber(value: Self.maxTokens)], dataType: .int32) else {
            return Array(repeating: nil, count: n)
        }
        for (row, text) in texts.enumerated() {
            let encoded = tokenizer.encode(text, maxLength: Self.maxTokens)
            for col in 0..<Self.maxTokens {
                idsArray[row * Self.maxTokens + col] = NSNumber(value: encoded.inputIds[col])
                maskArray[row * Self.maxTokens + col] = NSNumber(value: encoded.attentionMask[col])
            }
        }
        do {
            let input = try MLDictionaryFeatureProvider(dictionary: [
                "input_ids": MLFeatureValue(multiArray: idsArray),
                "attention_mask": MLFeatureValue(multiArray: maskArray),
            ])
            let output = try model.prediction(from: input)
            guard let arr = output.featureValue(for: "text_embeds")?.multiArrayValue else {
                return Array(repeating: nil, count: n)
            }
            // 输出 [N,512]。
            let dim = arr.count / max(n, 1)
            var out: [CLIPEmbedding?] = []
            for row in 0..<n {
                var vec = [Float](repeating: 0, count: dim)
                for i in 0..<dim {
                    vec[i] = Float(arr[row * dim + i].doubleValue)
                }
                out.append(CLIPEmbedding(Self.l2Normalize(vec)))
            }
            return out
        } catch {
            return Array(repeating: nil, count: n)
        }
    }

    private static func l2Normalize(_ v: [Float]) -> [Float] {
        var norm: Float = 0
        for x in v { norm += x * x }
        norm = sqrt(norm)
        guard norm > 0 else { return v }
        return v.map { $0 / norm }
    }
}

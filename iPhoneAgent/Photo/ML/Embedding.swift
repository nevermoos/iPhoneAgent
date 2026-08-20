// Embedding.swift
// 特征向量的内存表示与（反）序列化、距离工具。
// FaceEmbedding：人脸 embedding（来自 CoreML 模型或 Vision 裁剪特征兜底）。
// FeaturePrint：整图视觉特征指纹（Vision 生成，用于相似/重复检测与无模型场景兜底）。

import Foundation

/// 人脸 embedding：归一化后的浮点向量。
struct FaceEmbedding {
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
    static func from(_ data: Data) -> FaceEmbedding? {
        guard data.count % MemoryLayout<Float>.stride == 0 else { return nil }
        let count = data.count / MemoryLayout<Float>.stride
        var floats = [Float](repeating: 0, count: count)
        floats.withUnsafeMutableBytes { ptr in
            _ = data.copyBytes(to: ptr)
        }
        return FaceEmbedding(floats)
    }

    /// 余弦相似度，范围 [-1, 1]；任一向量为空返回 0。
    func cosine(to other: FaceEmbedding) -> Float {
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

    /// 余弦距离 = 1 - 余弦相似度。
    func distance(to other: FaceEmbedding) -> Float {
        1 - cosine(to: other)
    }
}

/// 整图特征指纹（2048-bit 视觉特征）。内部以归一化向量存储，支持余弦与汉明距离。
struct FeaturePrint {
    /// 归一化后的浮点向量（Vision 输出长度通常为 2048）。
    let vector: [Float]

    init(vector: [Float]) {
        self.vector = vector
    }

    /// 从 Vision 返回的 Data（Float 数组）构造；失败返回 nil。
    static func from(_ data: Data) -> FeaturePrint? {
        guard data.count % MemoryLayout<Float>.stride == 0 else { return nil }
        let count = data.count / MemoryLayout<Float>.stride
        var floats = [Float](repeating: 0, count: count)
        floats.withUnsafeMutableBytes { ptr in
            _ = data.copyBytes(to: ptr)
        }
        return FeaturePrint(vector: floats)
    }

    /// 余弦相似度。
    func cosine(to other: FeaturePrint) -> Float {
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

    /// 将向量二值化为 0/1 序列后计算汉明距离（不同 bit 数）。
    func hamming(to other: FeaturePrint) -> Int {
        guard !vector.isEmpty, vector.count == other.vector.count else { return Int.max }
        var diff = 0
        for i in 0..<vector.count {
            let a = vector[i] >= 0 ? 1 : 0
            let b = other.vector[i] >= 0 ? 1 : 0
            if a != b { diff += 1 }
        }
        return diff
    }
}

// FaceRecognizer.swift
// 人脸识别协议与返回值定义。具体实现可为 CoreML（有模型）或 Vision 兜底（无模型）。

import UIKit

/// 单张人脸的检测结果：归一化框 + embedding。
struct FaceDetection {
    /// 归一化坐标系下的人脸框（x,y,w,h ∈ [0,1]，相对整图）。
    let boundingBox: CGRect
    let embedding: FaceEmbedding
}

/// 人脸识别器：检测人脸并提取 embedding。
protocol FaceRecognizer {
    /// 当前实现是否可用（模型缺失时为 false）。
    var isAvailable: Bool { get }

    /// 对一张图检测所有人脸并返回 embedding。
    /// - Parameter image: 已解码的 UIImage。
    /// - Throws: 图像无效或推理失败时抛出。
    func detectAndEmbed(_ image: UIImage) async throws -> [FaceDetection]
}

// SceneClassifier.swift
// 场景/物体分类协议与返回值。有 CoreML 模型时输出标签；无模型时返回空（Null 实现）。

import UIKit

/// 单条场景/物体分类结果。
struct PhotoSceneClassification {
    let label: String
    let confidence: Float
}

/// 场景分类器：为单张图产出若干标签（可多标签）。
protocol SceneClassifier {
    /// 当前实现是否可用。
    var isAvailable: Bool { get }

    /// 分类单张图。
    /// - Returns: 标签数组（置信度 ≥ 阈值由调用方筛选；无模型时返回空数组）。
    func classify(_ image: UIImage) async throws -> [PhotoSceneClassification]
}

// FeatureExtractor.swift
// 整图特征指纹提取协议（用于相似/重复检测与无模型场景兜底）。

import UIKit

/// 整图视觉特征提取器。
protocol FeatureExtractor {
    /// 提取单张图的视觉特征指纹。
    func extract(_ image: UIImage) async throws -> FeaturePrint
}

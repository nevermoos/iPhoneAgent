// MLModelProvider.swift
// 端侧模型集成的「唯一决策入口」。有可用 CoreML 模型则用 CoreML，否则回退：
//   - 人脸：VisionFaceRecognizer（人脸框 + 裁剪特征）
//   - 场景：CoreMLSceneClassifier（有模型时）；缺失时回退 HeuristicSceneClassifier
//           （基于图像统计 + Vision 内置人脸检测，纯本地、离线可用，无需任何模型）
//   - 特征指纹：VisionFeatureExtractor
// 保证仓库当前无 .mlmodelc 时 App 仍可编译运行。

import UIKit

struct MLModelProvider {

    static let shared = MLModelProvider()

    /// 人脸识别器（有模型=CoreML，无=Vision 兜底）。
    let faceRecognizer: FaceRecognizer
    /// 场景分类器（有模型=CoreMLSceneClassifier，无=HeuristicSceneClassifier 离线兜底）。
    let sceneClassifier: SceneClassifier
    /// 整图特征指纹提取器（始终为 Vision）。
    let featureExtractor: FeatureExtractor

    /// 是否有真实 CoreML 模型可用（供 UI 展示）。
    let modelLoaded: Bool

    private init() {
        // 优先用参考工程同款 w600k_mbf（insightface MBF，512 维 ArcFace）；
        // 加载失败时回退到旧的 FaceEmbedding 占位模型，再回退到 Vision 兜底。
        if let fr = MBFFaceRecognizer() {
            self.faceRecognizer = fr
            self.modelLoaded = true
        } else if let fr = CoreMLFaceRecognizer(modelName: "FaceEmbedding") {
            self.faceRecognizer = fr
            self.modelLoaded = true
        } else {
            self.faceRecognizer = VisionFaceRecognizer()
            self.modelLoaded = false
        }

        if let sc = CoreMLSceneClassifier(modelName: "SceneClassifier") {
            self.sceneClassifier = sc
        } else {
            // 无 CoreML 场景模型：回退到基于图像统计 + Vision 人脸检测的兜底分类器，
            // 保证离线也能产出场景标签。
            self.sceneClassifier = HeuristicSceneClassifier()
        }

        self.featureExtractor = VisionFeatureExtractor()
    }

    /// 重新评估当前可用识别器（预留热加载入口；当前状态在 init 时确定）。
    func resolveActive() {
        // 状态在 init 固定；若后续支持运行时替换模型，可在此切换并通知订阅者。
    }
}

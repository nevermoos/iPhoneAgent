// MLModelProvider.swift
// 端侧模型集成的「唯一决策入口」。有可用 CoreML 模型则用 CoreML，否则回退：
//   - 人脸：VisionFaceRecognizer（人脸框 + 裁剪特征）
//   - 场景：CLIPSceneClassifier（Chinese-CLIP 可用时，60 个中文 tag 零样本分类 + 语义搜索 embedding）；
//           缺失时回退 HeuristicSceneClassifier（基于图像统计 + Vision 内置人脸检测，离线可用）
//   - 特征指纹：VisionFeatureExtractor
//   - CLIP image encoder：Chinese-CLIP 可用时供语义搜索与场景分类复用
// 保证仓库无 .mlpackage 时 App 仍可编译运行。

import UIKit

struct MLModelProvider {

    static let shared = MLModelProvider()

    /// 人脸识别器（有模型=CoreML，无=Vision 兜底）。
    let faceRecognizer: FaceRecognizer
    /// 场景分类器（Chinese-CLIP 可用=CLIPSceneClassifier，无=HeuristicSceneClassifier 离线兜底）。
    let sceneClassifier: SceneClassifier
    /// 整图特征指纹提取器（始终为 Vision）。
    let featureExtractor: FeatureExtractor
    /// Chinese-CLIP image encoder（供语义搜索与场景分类复用）；模型不可用时为 nil。
    let clipImageEncoder: ChineseCLIPImageEncoder?
    /// CLIP 场景分类器（强类型引用，用于复用 image embedding）；Chinese-CLIP 不可用时为 nil。
    let clipSceneClassifier: CLIPSceneClassifier?

    /// 是否有真实 CoreML 模型可用（供 UI 展示）。
    let modelLoaded: Bool
    /// Chinese-CLIP 是否可用（供语义搜索功能门控）。
    let clipAvailable: Bool

    private init() {
        // 优先用 w600k_mbf（insightface MBF，512 维 ArcFace）；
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

        // 场景分类：优先用 Chinese-CLIP 的零样本分类（60 个中文 tag）。
        // Chinese-CLIP 可用时同时暴露 image encoder 供语义搜索复用。
        if let clipSC = CLIPSceneClassifier(),
           let imgEnc = ChineseCLIPImageEncoder() {
            self.sceneClassifier = clipSC
            self.clipSceneClassifier = clipSC
            self.clipImageEncoder = imgEnc
            self.clipAvailable = true
        } else {
            // Chinese-CLIP 不可用：回退到基于图像统计 + Vision 人脸检测的兜底分类器，
            // 保证离线也能产出场景标签。语义搜索功能在 clipAvailable=false 时门控关闭。
            self.sceneClassifier = HeuristicSceneClassifier()
            self.clipSceneClassifier = nil
            self.clipImageEncoder = nil
            self.clipAvailable = false
        }

        self.featureExtractor = VisionFeatureExtractor()
    }

    /// 重新评估当前可用识别器（预留热加载入口；当前状态在 init 时确定）。
    func resolveActive() {
        // 状态在 init 固定；若后续支持运行时替换模型，可在此切换并通知订阅者。
    }
}

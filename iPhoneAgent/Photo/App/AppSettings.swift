// AppSettings.swift
// 全局设置项（UserDefaults 支撑）。
//
// 注意：人脸/场景聚类阈值不再暴露给用户调节，统一采用参考工程 FaceCluster 的最优默认值。
// 参考工程能「聚得准」的关键之一就是固定阈值 + 两阶段算法，用户调参反而容易劣化效果。

import Foundation
import Combine

final class AppSettings: ObservableObject {

    static let shared = AppSettings()

    /// 人脸聚类 KNN 连边相似度阈值（参考工程 embeddingThreshold = 0.65）。
    /// 固定常量，不暴露给用户。
    let faceThreshold: Double = 0.65

    /// 场景视觉相似度阈值（基于 FeaturePrint 余弦，参考 CLIP 场景聚类的经验值）。
    /// 固定常量，不暴露给用户。
    let sceneSimilarityThreshold: Double = 0.82

    @Published var autoAnalyzeNewPhotos: Bool {
        didSet { UserDefaults.standard.set(autoAnalyzeNewPhotos, forKey: Key.autoAnalyzeNewPhotos) }
    }

    @Published var onlyAnalyzeWhenCharging: Bool {
        didSet { UserDefaults.standard.set(onlyAnalyzeWhenCharging, forKey: Key.onlyAnalyzeWhenCharging) }
    }

    @Published var includeICloudResources: Bool {
        didSet { UserDefaults.standard.set(includeICloudResources, forKey: Key.includeICloudResources) }
    }

    /// 模型是否已加载（供 UI 展示；无模型时为 false，走 Vision 兜底）。
    @Published var modelLoaded: Bool = false

    /// 兼容旧代码：场景置信度阈值（已废弃，HeuristicSceneClassifier 不再使用）。
    var sceneConfidenceThreshold: Double { 0.5 }

    private enum Key {
        static let autoAnalyzeNewPhotos = "setting.autoAnalyzeNewPhotos"
        static let onlyAnalyzeWhenCharging = "setting.onlyAnalyzeWhenCharging"
        static let includeICloudResources = "setting.includeICloudResources"
    }

    init() {
        let defaults: [String: Any] = [
            Key.autoAnalyzeNewPhotos: true,
            Key.onlyAnalyzeWhenCharging: false,
            Key.includeICloudResources: false
        ]
        UserDefaults.standard.register(defaults: defaults)

        self.autoAnalyzeNewPhotos = UserDefaults.standard.bool(forKey: Key.autoAnalyzeNewPhotos)
        self.onlyAnalyzeWhenCharging = UserDefaults.standard.bool(forKey: Key.onlyAnalyzeWhenCharging)
        self.includeICloudResources = UserDefaults.standard.bool(forKey: Key.includeICloudResources)
    }
}

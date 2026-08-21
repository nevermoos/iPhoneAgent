// AnalysisPipeline.swift
// 分析编排：拉取待处理照片 → 逐张提取特征/识别 → 落盘 → 完成后整体聚类（人物/场景/相似）。
// 全部特征提取与写入在后台进行，单张失败不影响整体。

import Photos
import Foundation
import UIKit

struct AnalysisPipeline {

    let photoRepo: PhotoAnalysisRepository
    let personRepo: PersonClusterRepository
    let sceneRepo: SceneTagRepository
    let duplicateRepo: DuplicateRepository
    let progressRepo: AnalysisProgressRepository
    let mlProvider: MLModelProvider
    let settings: AppSettings
    let photoLibrary: PhotoLibraryManager

    /// 每批处理数量（控制内存与进度粒度）。
    let batchSize = 50

    /// 运行分析。
    /// - Parameter incremental: true 时从上次断点续算（仅处理未分析项）。
    func run(incremental: Bool = true) async {
        guard PHPhotoLibrary.authorizationStatus(for: .readWrite) == .authorized ||
              PHPhotoLibrary.authorizationStatus(for: .readWrite) == .limited else {
            return
        }

        let allIDs = photoLibrary.fetchAllImageLocalIdentifiers()
        var progress = await progressRepo.load()

        let pending: [String]
        if incremental, progress.status == .paused,
           let last = progress.lastProcessedLocalIdentifier,
           let idx = allIDs.firstIndex(of: last), idx + 1 < allIDs.count {
            // 断点续算：但要先排除已分析（达到当前 analysisVersion）项，避免重复处理
            // 「续算」位置之前的旧版本数据会被视作未分析、混进后续批处理。
            let analyzed = await photoRepo.analyzedLocalIdentifiers()
            pending = Array(allIDs[(idx + 1)...]).filter { !analyzed.contains($0) }
                + allIDs.prefix(idx + 1).filter { !analyzed.contains($0) }
        } else {
            let analyzed = await photoRepo.analyzedLocalIdentifiers()
            pending = allIDs.filter { !analyzed.contains($0) }
        }

        let baseProcessed = allIDs.count - pending.count
        progress = AnalysisProgressValue(
            singletonID: progress.singletonID,
            totalCount: allIDs.count,
            processedCount: baseProcessed,
            status: .running,
            lastProcessedLocalIdentifier: progress.lastProcessedLocalIdentifier,
            faceThresholdSnapshot: settings.faceThreshold
        )
        try? await progressRepo.save(progress)
        post(progress)

        var processed = baseProcessed
        for batch in stride(from: 0, to: pending.count, by: batchSize) {
            let end = min(batch + batchSize, pending.count)
            let slice = Array(pending[batch..<end])
            for localID in slice {
                // 暂停响应：在每张照片处理前检查 Task 取消状态，
                // 取消后立即退出循环，保证「点击暂停就暂停」。
                try? await Task.checkCancellation()
                await processOne(localID)
                processed += 1
                progress.processedCount = processed
                progress.lastProcessedLocalIdentifier = localID
                try? await progressRepo.save(progress)
                post(progress)
            }
        }

        // 若被取消（用户暂停），跳过聚类阶段并提前结束。
        if Task.isCancelled {
            let paused = AnalysisProgressValue(
                singletonID: progress.singletonID,
                totalCount: allIDs.count,
                processedCount: processed,
                status: .paused,
                lastProcessedLocalIdentifier: progress.lastProcessedLocalIdentifier,
                faceThresholdSnapshot: progress.faceThresholdSnapshot
            )
            try? await progressRepo.save(paused)
            post(paused)
            return
        }

        await clusterAll()

        progress.status = .completed
        progress.processedCount = allIDs.count
        try? await progressRepo.save(progress)
        post(progress)
    }

    /// 清空全部分析结果（照片分析 + 人脸记录 + 进度），用于「重新整理」全量重算。
    /// 聚类结果（人物 / 场景 / 重复）由后续 `run` 的 `clusterAll` 重新生成并覆盖旧值。
    func resetAll() async {
        try? await photoRepo.deleteAll()
        let p = await progressRepo.load()
        let reset = AnalysisProgressValue(
            singletonID: p.singletonID,
            totalCount: 0,
            processedCount: 0,
            status: .idle,
            lastProcessedLocalIdentifier: nil,
            faceThresholdSnapshot: p.faceThresholdSnapshot
        )
        try? await progressRepo.save(reset)
    }

    // MARK: - 单张处理

    private func processOne(_ localID: String) async {
        guard let image = await photoLibrary.analysisImage(for: localID) else { return }
        do {
            let faces = try await mlProvider.faceRecognizer.detectAndEmbed(image)

            // CLIP 编码 + 场景分类：MobileCLIP 可用时，先提取 image embedding，
            // 再用该 embedding 做零样本场景分类（复用 embedding，避免重复编码）。
            // MobileCLIP 不可用时回退到 HeuristicSceneClassifier（基于图像统计）。
            let clipEmbedding: CLIPEmbedding? = await mlProvider.clipImageEncoder?.encode(image)
            let clipData: Data? = clipEmbedding?.toData()
            let scenes: [PhotoSceneClassification]
            if let emb = clipEmbedding, let clipSC = mlProvider.clipSceneClassifier {
                scenes = clipSC.classifyByEmbedding(emb)
            } else {
                scenes = try await mlProvider.sceneClassifier.classify(image)
            }

            let fp = try? await mlProvider.featureExtractor.extract(image)
            let pHash = PerceptualHash().compute(image)

            let faceValues: [FaceRecordValue] = faces.map { d in
                FaceRecordValue(
                    id: UUID().uuidString,
                    localIdentifier: localID,
                    boundingBox: d.boundingBox,
                    embedding: d.embedding,
                    personClusterID: nil
                )
            }
            let firstEmbedding = faces.first?.embedding.toData()
            let featureData: Data? = fp.map { fpValue -> Data in
                let v = fpValue.vector
                return v.withUnsafeBytes { Data($0) }
            }
            let value = PhotoAnalysisValue(
                id: localID,
                analysisVersion: CoreDataPhotoAnalysisRepository.currentAnalysisVersion,
                featurePrintData: featureData,
                faceEmbeddingData: firstEmbedding,
                clipEmbeddingData: clipData,
                perceptualHash: pHash,
                detectedFaceCount: faces.count,
                isAnalyzed: true,
                analyzedAt: Date(),
                duplicateGroupID: nil,
                sceneLabels: []
            )
            let minConfidence = Float(settings.sceneConfidenceThreshold)
            let labels = scenes.filter { $0.confidence >= minConfidence }.map { $0.label }
            try? await photoRepo.upsert(value, faces: faceValues, sceneLabels: labels)
        } catch {
            // 单张失败吞掉，不中断整批。
        }
    }

    // MARK: - 聚类

    private func clusterAll() async {
        let faceInputs = await photoRepo.fetchFaceInputs()
        let clusterResults = FaceClusterer().cluster(faceInputs, threshold: settings.faceThreshold)
        try? await personRepo.storeClusters(clusterResults)

        // 场景分组：合并两类标签。
        //   1) CLIP 语义标签：基于每张照片命中的 50 个 CLIP 场景 tag（sceneLabelsCSV）。
        //   2) 视觉相似分组：基于 FeaturePrint 余弦相似度的视觉聚类（同一场景/事件）。
        // 两者都存入 SceneTag 关系，UI 可统一展示。
        let sceneLabelInputs = await photoRepo.fetchSceneInputs()
        let semanticResults = SceneGrouper().groupByLabels(sceneLabelInputs)
        let featureInputs = await photoRepo.fetchFeaturePrintInputs()
        let visualResults = SceneGrouper().group(featureInputs)
        let allSceneResults = semanticResults + visualResults
        try? await sceneRepo.storeSceneTags(allSceneResults)

        let simInputs = await photoRepo.fetchSimilarityInputs()
        let dupResults = SimilarityDetector().detect(simInputs)
        try? await duplicateRepo.storeGroups(dupResults)
    }

    private func post(_ progress: AnalysisProgressValue) {
        NotificationCenter.default.post(name: .analysisProgressDidUpdate, object: progress)
    }
}

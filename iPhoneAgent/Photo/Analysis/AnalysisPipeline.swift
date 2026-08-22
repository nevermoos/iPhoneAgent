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
        // 暂停响应：批与张两级检查 Task.isCancelled，取消后立即退出（当前张不再开始）。
        // 注意不能用 `try? await Task.checkCancellation()`——try? 会吞掉 CancellationError
        // 继续执行下一行，循环根本不会退出（这正是「按暂停后分析还在偷偷跑」的根因）。
        outerLoop: for batch in stride(from: 0, to: pending.count, by: batchSize) {
            if Task.isCancelled { break }
            let end = min(batch + batchSize, pending.count)
            let slice = Array(pending[batch..<end])
            for localID in slice {
                if Task.isCancelled { break outerLoop }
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
        // 暂停响应：任务已取消时不再开始新照片（含最耗时的原图 IO）。
        guard !Task.isCancelled else { return }
        guard let image = await photoLibrary.analysisImage(for: localID) else { return }
        // 图片加载后再次检查：IO 期间用户可能按了暂停，此时放弃该张
        // （未写库、未计数，续算时会重新处理，进度不会错）。
        guard !Task.isCancelled else { return }
        do {
            let faces = try await mlProvider.faceRecognizer.detectAndEmbed(image)

            // CLIP 编码 + 场景分类：Chinese-CLIP 可用时，先提取 image embedding，
            // 再用该 embedding 做零样本场景分类（复用 embedding，避免重复编码）。
            // Chinese-CLIP 不可用时回退到 HeuristicSceneClassifier（基于图像统计）。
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
        // 人物聚类：与人脉模块「从相册聚类添加人物」（LocalFaceClusterService）使用
        // 同一套算法与阈值——RelateoFaceClusteringAlgorithm 两阶段（贪心指派 + 簇间合并），
        // 保证照片页人物与人脉聚类的人物数量、分组逻辑完全一致。
        // 样本粒度也一致：每张照片的每张人脸（FaceRecord）都是独立聚类样本。
        let faceInputs = await photoRepo.fetchFaceInputs()
        let clusterResults = Self.clusterFaces(faceInputs)
        try? await personRepo.storeClusters(clusterResults)

        // 场景分组：完全由 CLIP 语义标签驱动（多标签，一张照片可归入多个场景）。
        // 每次整理都用「最新标签库 + 已存 CLIP embedding」重新分类并写回 sceneLabelsCSV——
        // 标签库/阈值调整后无需重新编码照片（秒级重分类）。
        // 不再使用 FeaturePrint 视觉聚类（它只能产出「场景一/场景二」这类无语义名称）。
        if let clipClassifier = mlProvider.clipSceneClassifier {
            let clipInputs = await photoRepo.fetchCLIPInputs()
            var labelEntries: [(localIdentifier: String, labels: [String])] = []
            labelEntries.reserveCapacity(clipInputs.count)
            for input in clipInputs {
                let labels = CLIPSceneClassifier.toLabels(
                    clipClassifier.classifyByEmbedding(input.embedding)
                )
                labelEntries.append((localIdentifier: input.localIdentifier, labels: labels))
            }
            if !labelEntries.isEmpty {
                try? await photoRepo.updateSceneLabels(labelEntries)
            }
            // 用重分类后的标签直接生成分组（无需再读回数据库）。
            let groupInputs = labelEntries.map { entry in
                SceneGroupInput(localIdentifier: entry.localIdentifier, labels: entry.labels)
            }
            let semanticResults = SceneGrouper().groupByLabels(groupInputs)
            try? await sceneRepo.storeSceneTags(semanticResults)
        } else {
            // Chinese-CLIP 不可用：回退读已存标签（HeuristicSceneClassifier 写入的）。
            let sceneLabelInputs = await photoRepo.fetchSceneInputs()
            let semanticResults = SceneGrouper().groupByLabels(sceneLabelInputs)
            try? await sceneRepo.storeSceneTags(semanticResults)
        }

        let simInputs = await photoRepo.fetchSimilarityInputs()
        let dupResults = SimilarityDetector().detect(simInputs)
        try? await duplicateRepo.storeGroups(dupResults)
    }

    /// 人脸聚类（与人脉 LocalFaceClusterService 完全同款）。
    ///
    /// 使用 RelateoFaceClusteringAlgorithm 默认配置（embeddingThreshold 0.45 /
    /// groupMergeThreshold 0.40 / minClusterSize 1），簇内按到质心距离升序排列，
    /// 首位即代表样本——与人脉聚类结果页的代表头像选择逻辑一致。
    ///
    /// 成员统计语义：
    ///   - memberFaceIDs：簇内全部人脸记录 id（精确指派归属用）；
    ///   - memberLocalIdentifiers：去重后的照片 id（同一人一图多脸只计一张照片），
    ///     与关系图谱 fetchCooccurrence 的 photoCount 口径一致。
    static func clusterFaces(_ faces: [FaceClusterInput]) -> [PersonClusterResult] {
        guard !faces.isEmpty else { return [] }
        let embeddings = faces.map { $0.embedding.vector }
        let groups = RelateoFaceClusteringAlgorithm.cluster(
            embeddings: embeddings,
            config: RelateoFaceClusteringConfig.default
        )
        return groups.map { indices in
            let ordered = indices.map { faces[$0] }
            // 照片数：按 localIdentifier 去重（保序），一人一图多脸只算一张。
            var seenIDs = Set<String>()
            var uniqueLocalIDs: [String] = []
            for f in ordered where seenIDs.insert(f.localIdentifier).inserted {
                uniqueLocalIDs.append(f.localIdentifier)
            }
            let representative = ordered.first?.localIdentifier ?? ""
            return PersonClusterResult(
                clusterID: UUID().uuidString,
                memberLocalIdentifiers: uniqueLocalIDs,
                memberFaceIDs: ordered.map { $0.faceID },
                representativeLocalIdentifier: representative
            )
        }
    }

    private func post(_ progress: AnalysisProgressValue) {
        NotificationCenter.default.post(name: .analysisProgressDidUpdate, object: progress)
    }
}

// PhotoAnalysisRepository.swift
// 单张照片分析结果的持久化：已分析集合、增量差集、写入、以及为聚类/相似检测提供的查询。

import CoreData
import Foundation

protocol PhotoAnalysisRepository {
    /// 已分析照片的 localIdentifier 集合。
    func analyzedLocalIdentifiers() async -> Set<String>
    /// 在所有照片中剔除已分析项，返回待处理列表（保持入参顺序）。
    func unanalyzed(from all: [String]) async -> [String]
    /// 写入/更新单张照片分析结果与人脸记录。
    func upsert(_ value: PhotoAnalysisValue, faces: [FaceRecordValue], sceneLabels: [String]) async throws
    /// 删除全部分析结果与人脸记录（用于「重新整理」全量重算）。
    func deleteAll() async throws
    /// 提取所有人脸输入（用于人物聚类）。
    func fetchFaceInputs() async -> [FaceClusterInput]
    /// 提取所有照片的场景标签输入（用于场景分组）。
    func fetchSceneInputs() async -> [SceneGroupInput]
    /// 提取所有照片的视觉特征指纹（用于场景视觉聚类）。
    func fetchFeaturePrintInputs() async -> [FeaturePrintClusterInput]
    /// 提取所有照片的相似检测输入（用于重复/相似分组）。
    func fetchSimilarityInputs() async -> [SimilarityInput]
    /// 提取所有照片的 CLIP embedding（用于语义搜索对比）。
    func fetchCLIPInputs() async -> [CLIPSearchInput]
    /// 读取单张照片分析结果（含场景标签）。
    func fetchAnalysis(for localIdentifier: String) async -> PhotoAnalysisValue?
}

struct CoreDataPhotoAnalysisRepository: PhotoAnalysisRepository {

    let controller: PersistenceController

    /// 当前分析版本。人脸识别模型/对齐算法变更后递增，使旧版本数据被视作未分析，
    /// 自动重算（embedding 维度变化、关键点坐标系修复后必须重算，否则新旧 embedding
    /// 混在一起聚类必然乱）。
    /// v3：加入 MobileCLIP-S0 场景 embedding（512 维 CLIP），旧版本数据无 clipEmbedding，
    /// 需重算以补充场景分类与语义搜索能力。
    static let currentAnalysisVersion = 3

    /// 已分析照片（达到当前 `analysisVersion`）的 localIdentifier 集合。
    /// 旧版本数据（占位模型/embedding 维度错误）会被视作未分析，触发重算。
    func analyzedLocalIdentifiers() async -> Set<String> {
        (try? await controller.performBackgroundRead { context in
            let req: NSFetchRequest<PhotoAnalysis> = PhotoAnalysis.fetchRequest()
            req.predicate = NSPredicate(format: "analysisVersion >= %d", Self.currentAnalysisVersion)
            req.propertiesToFetch = ["localIdentifier"]
            let all = try context.fetch(req)
            return Set(all.compactMap { $0.localIdentifier })
        }) ?? []
    }

    func unanalyzed(from all: [String]) async -> [String] {
        let analyzed = await analyzedLocalIdentifiers()
        return all.filter { !analyzed.contains($0) }
    }

    func deleteAll() async throws {
        try await controller.performBackgroundTask { context in
            // 先删人脸记录，再删照片分析（显式双删，避免依赖未配置的级联规则）。
            let faceReq: NSFetchRequest<FaceRecord> = FaceRecord.fetchRequest()
            for f in try context.fetch(faceReq) { context.delete(f) }
            let req: NSFetchRequest<PhotoAnalysis> = PhotoAnalysis.fetchRequest()
            for p in try context.fetch(req) { context.delete(p) }
        }
    }

    func upsert(_ value: PhotoAnalysisValue, faces: [FaceRecordValue], sceneLabels: [String]) async throws {
        try await controller.performBackgroundTask { context in
            let req: NSFetchRequest<PhotoAnalysis> = PhotoAnalysis.fetchRequest()
            req.predicate = NSPredicate(format: "localIdentifier == %@", value.id)
            req.fetchLimit = 1
            let photo: PhotoAnalysis
            if let existing = try context.fetch(req).first {
                photo = existing
            } else {
                photo = PhotoAnalysis(context: context)
                photo.localIdentifier = value.id
            }
            photo.analysisVersion = Int32(value.analysisVersion)
            photo.featurePrint = value.featurePrintData
            photo.faceEmbedding = value.faceEmbeddingData
            photo.clipEmbedding = value.clipEmbeddingData
            photo.perceptualHash = value.perceptualHash
            photo.detectedFaceCount = Int32(value.detectedFaceCount)
            photo.isAnalyzed = true
            photo.analyzedAt = Date()
            photo.sceneLabelsCSV = sceneLabels.joined(separator: ",")

            if let existingFaces = photo.faces as? Set<FaceRecord> {
                for f in existingFaces { context.delete(f) }
            }
            for face in faces {
                let fr = FaceRecord(context: context)
                fr.id = face.id
                fr.localIdentifier = face.localIdentifier
                fr.bboxX = Double(face.boundingBox.origin.x)
                fr.bboxY = Double(face.boundingBox.origin.y)
                fr.bboxW = Double(face.boundingBox.width)
                fr.bboxH = Double(face.boundingBox.height)
                fr.embedding = face.embedding.toData()
                fr.personClusterID = face.personClusterID
                fr.photo = photo
            }
        }
    }

    func fetchFaceInputs() async -> [FaceClusterInput] {
        (try? await controller.performBackgroundRead { context in
            let req: NSFetchRequest<FaceRecord> = FaceRecord.fetchRequest()
            let all = try context.fetch(req)
            return all.compactMap { fr in
                guard let localID = fr.localIdentifier,
                      let data = fr.embedding,
                      let embedding = FaceEmbedding.from(data) else { return nil }
                return FaceClusterInput(faceID: fr.id, localIdentifier: localID, embedding: embedding)
            }
        }) ?? []
    }

    func fetchSceneInputs() async -> [SceneGroupInput] {
        (try? await controller.performBackgroundRead { context in
            let req: NSFetchRequest<PhotoAnalysis> = PhotoAnalysis.fetchRequest()
            req.predicate = NSPredicate(format: "sceneLabelsCSV != nil AND sceneLabelsCSV != ''")
            let all = try context.fetch(req)
            return all.compactMap { pa in
                let localID = pa.localIdentifier
                guard let csv = pa.sceneLabelsCSV, !csv.isEmpty else { return nil }
                return SceneGroupInput(localIdentifier: localID, labels: csv.components(separatedBy: ","))
            }
        }) ?? []
    }

    func fetchFeaturePrintInputs() async -> [FeaturePrintClusterInput] {
        (try? await controller.performBackgroundRead { context in
            let req: NSFetchRequest<PhotoAnalysis> = PhotoAnalysis.fetchRequest()
            req.predicate = NSPredicate(format: "featurePrint != nil")
            let all = try context.fetch(req)
            return all.compactMap { pa in
                let localID = pa.localIdentifier
                guard let data = pa.featurePrint,
                      let fp = FeaturePrint.from(data) else { return nil }
                return FeaturePrintClusterInput(localIdentifier: localID, featurePrint: fp)
            }
        }) ?? []
    }

    func fetchSimilarityInputs() async -> [SimilarityInput] {
        (try? await controller.performBackgroundRead { context in
            let req: NSFetchRequest<PhotoAnalysis> = PhotoAnalysis.fetchRequest()
            req.predicate = NSPredicate(format: "perceptualHash != nil AND perceptualHash != ''")
            let all = try context.fetch(req)
            return all.compactMap { pa in
                let localID = pa.localIdentifier
                guard let ph = pa.perceptualHash else { return nil }
                return SimilarityInput(localIdentifier: localID, perceptualHash: ph, sizeScore: 0)
            }
        }) ?? []
    }

    func fetchCLIPInputs() async -> [CLIPSearchInput] {
        (try? await controller.performBackgroundRead { context in
            let req: NSFetchRequest<PhotoAnalysis> = PhotoAnalysis.fetchRequest()
            req.predicate = NSPredicate(format: "clipEmbedding != nil")
            let all = try context.fetch(req)
            return all.compactMap { pa in
                let localID = pa.localIdentifier
                guard let data = pa.clipEmbedding,
                      let emb = CLIPEmbedding.from(data) else { return nil }
                return CLIPSearchInput(localIdentifier: localID, embedding: emb)
            }
        }) ?? []
    }

    func fetchAnalysis(for localIdentifier: String) async -> PhotoAnalysisValue? {
        (try? await controller.performBackgroundRead { context in
            let req: NSFetchRequest<PhotoAnalysis> = PhotoAnalysis.fetchRequest()
            req.predicate = NSPredicate(format: "localIdentifier == %@", localIdentifier)
            req.fetchLimit = 1
            guard let pa = try context.fetch(req).first else { return nil }
            let labels = (pa.sceneLabelsCSV ?? "").components(separatedBy: ",").filter { !$0.isEmpty }
            return PhotoAnalysisValue(
                id: pa.localIdentifier,
                analysisVersion: Int(pa.analysisVersion),
                featurePrintData: pa.featurePrint,
                faceEmbeddingData: pa.faceEmbedding,
                clipEmbeddingData: pa.clipEmbedding,
                perceptualHash: pa.perceptualHash,
                detectedFaceCount: Int(pa.detectedFaceCount),
                isAnalyzed: pa.isAnalyzed,
                analyzedAt: pa.analyzedAt,
                duplicateGroupID: pa.duplicateGroupID,
                sceneLabels: labels
            )
        }) ?? nil
    }
}

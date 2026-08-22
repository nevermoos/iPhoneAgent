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
    /// 批量更新照片的场景标签（sceneLabelsCSV）。
    /// 标签库/阈值调整后用已存 CLIP embedding 快速重分类（无需重新编码照片）。
    func updateSceneLabels(_ entries: [(localIdentifier: String, labels: [String])]) async throws
    /// 读取单张照片分析结果（含场景标签）。
    func fetchAnalysis(for localIdentifier: String) async -> PhotoAnalysisValue?
    /// 人物共现快照（关系图谱）：每个人物的出现照片数 + 两两同框次数。
    func fetchCooccurrence() async -> PersonCooccurrenceSnapshot
}

/// 关系图谱共现快照（基于照片人脸检测结果）。
struct PersonCooccurrenceSnapshot {
    /// 图谱节点：一个人物聚类。
    struct Node: Identifiable {
        let clusterID: String
        let displayName: String?
        /// 该人物出现的照片数。
        let photoCount: Int
        /// 代表照片（用于头像裁切）。
        let representativeLocalID: String?
        var id: String { clusterID }
    }
    /// 图谱边：两个人物在 ≥1 张照片中同框。
    struct Edge: Identifiable {
        let clusterA: String
        let clusterB: String
        /// 两人同框的照片数（连线粗细 ∝ 该值）。
        let coCount: Int
        var id: String { clusterA < clusterB ? "\(clusterA)|\(clusterB)" : "\(clusterB)|\(clusterA)" }
    }
    let nodes: [Node]
    let edges: [Edge]
}

struct CoreDataPhotoAnalysisRepository: PhotoAnalysisRepository {

    let controller: PersistenceController

    /// 当前分析版本。人脸识别模型/对齐算法变更后递增，使旧版本数据被视作未分析，
    /// 自动重算（embedding 维度变化、关键点坐标系修复后必须重算，否则新旧 embedding
    /// 混在一起聚类必然乱）。
    /// v3：加入 MobileCLIP-S0 场景 embedding（512 维 CLIP），旧版本数据无 clipEmbedding，
    /// 需重算以补充场景分类与语义搜索能力。
    /// v4：切换为 Chinese-CLIP（中文原生，语义搜索/场景标签质量大幅提升）。
    /// 新旧 embedding 空间不兼容（同为 512 维但语义空间不同），
    /// 必须整体重算，否则中文搜索与场景标签结果错乱。
    static let currentAnalysisVersion = 4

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

    func updateSceneLabels(_ entries: [(localIdentifier: String, labels: [String])]) async throws {
        guard !entries.isEmpty else { return }
        try await controller.performBackgroundTask { context in
            // 一次批量取出，避免逐条查询（几千张照片时差一个量级）。
            let ids = entries.map { $0.localIdentifier }
            let req: NSFetchRequest<PhotoAnalysis> = PhotoAnalysis.fetchRequest()
            req.predicate = NSPredicate(format: "localIdentifier IN %@", ids)
            var byID: [String: PhotoAnalysis] = [:]
            for pa in try context.fetch(req) {
                byID[pa.localIdentifier] = pa
            }
            for entry in entries {
                guard let pa = byID[entry.localIdentifier] else { continue }
                pa.sceneLabelsCSV = entry.labels.joined(separator: ",")
            }
        }
    }

    func fetchCooccurrence() async -> PersonCooccurrenceSnapshot {
        (try? await controller.performBackgroundRead { context in
            // 1. 取全部已聚类的人脸记录，按照片分组。
            let faceReq: NSFetchRequest<FaceRecord> = FaceRecord.fetchRequest()
            faceReq.predicate = NSPredicate(format: "personClusterID != nil")
            let faces = try context.fetch(faceReq)

            // photoID -> 出现的人物簇集合（同图同人去重）
            var photoToClusters: [String: Set<String>] = [:]
            for f in faces {
                guard let photoID = f.localIdentifier,
                      let clusterID = f.personClusterID else { continue }
                photoToClusters[photoID, default: []].insert(clusterID)
            }
            guard !photoToClusters.isEmpty else {
                return PersonCooccurrenceSnapshot(nodes: [], edges: [])
            }

            // 2. 每簇出现照片数 + 两两同框计数。
            var clusterPhotoCount: [String: Int] = [:]
            var pairCount: [String: Int] = [:]  // "a|b"（a<b）-> coCount
            for (_, clusters) in photoToClusters {
                let list = Array(clusters)
                for c in list { clusterPhotoCount[c, default: 0] += 1 }
                for i in 0..<list.count {
                    for j in (i + 1)..<list.count {
                        let key = list[i] < list[j] ? "\(list[i])|\(list[j])" : "\(list[j])|\(list[i])"
                        pairCount[key, default: 0] += 1
                    }
                }
            }

            // 3. 簇展示名与代表照片。
            let clusterReq: NSFetchRequest<PersonCluster> = PersonCluster.fetchRequest()
            var clusterInfo: [String: (name: String?, repID: String?)] = [:]
            for c in try context.fetch(clusterReq) {
                clusterInfo[c.clusterID] = (c.displayName, c.representativeLocalIdentifier)
            }
            // 排除孤儿 faceClusterID（对应 PersonCluster 记录已不存在），避免「未命名」幽灵节点与错误共现。
            clusterPhotoCount = clusterPhotoCount.filter { clusterInfo[$0.key] != nil }
            pairCount = pairCount.filter { key, _ in
                let parts = key.split(separator: "|").map(String.init)
                return parts.count == 2 && clusterInfo[parts[0]] != nil && clusterInfo[parts[1]] != nil
            }

            // 4. 组装节点（含无同框关系的人物）与边。
            let nodes: [PersonCooccurrenceSnapshot.Node] = clusterPhotoCount
                .map { clusterID, count in
                    let info = clusterInfo[clusterID]
                    return PersonCooccurrenceSnapshot.Node(
                        clusterID: clusterID,
                        displayName: info?.name,
                        photoCount: count,
                        representativeLocalID: info?.repID
                    )
                }
                .sorted { $0.photoCount > $1.photoCount }

            let edges: [PersonCooccurrenceSnapshot.Edge] = pairCount
                .map { key, count in
                    let parts = key.split(separator: "|").map(String.init)
                    guard parts.count == 2 else {
                        return PersonCooccurrenceSnapshot.Edge(clusterA: "", clusterB: "", coCount: count)
                    }
                    return PersonCooccurrenceSnapshot.Edge(clusterA: parts[0], clusterB: parts[1], coCount: count)
                }
                .filter { !$0.clusterA.isEmpty && !$0.clusterB.isEmpty }
                .sorted { $0.coCount > $1.coCount }

            return PersonCooccurrenceSnapshot(nodes: nodes, edges: edges)
        }) ?? PersonCooccurrenceSnapshot(nodes: [], edges: [])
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

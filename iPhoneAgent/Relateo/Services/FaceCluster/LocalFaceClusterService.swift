// LocalFaceClusterService.swift
// 本地人脸聚类实现：Vision 人脸检测 + ArcFace 对齐 + w600k_mbf embedding + 纯 Swift 聚类。
//
// 替换了早期基于 VNFeaturePrint 的弱特征实现（聚类质量差的根因）。
// 保留 relateo 既有的 FaceClusterService 协议形状，上层 PhotoImportViewModel 零改动。

import Foundation
import CoreGraphics
import UIKit

struct LocalFaceClusterService: FaceClusterService {

    func clusterFaces(_ inputs: [RelateoFaceClusterInput]) async throws -> [FaceCluster] {
        let recognizer = MLModelProvider.shared.faceRecognizer

        // 1) 逐图检测人脸 + ArcFace embedding
        // 每张图可能含多个人脸，全部展开为待聚类样本。
        var samples: [(identifier: String, embedding: [Float], crop: CGImage)] = []
        for input in inputs {
            let detections: [FaceDetection] = (try? await recognizer.detectAndEmbed(UIImage(cgImage: input.image))) ?? []
            for det in detections {
                guard let crop = Self.cropFace(from: input.image, box: det.boundingBox) else { continue }
                samples.append((input.identifier, det.embedding.vector, crop))
            }
        }

        guard !samples.isEmpty else {
            throw RelateoError.faceDetectionFailed
        }

        // 2) 纯 Swift 两阶段聚类
        let embeddings = samples.map { $0.embedding }
        let groups = RelateoFaceClusteringAlgorithm.cluster(embeddings: embeddings, config: .default)

        // 3) 构造结果：每组取代表样本（簇内按到质心距离升序，首位最代表）
        return groups.map { indices in
            let repIndex = indices.first ?? 0
            let representative = samples[repIndex]
            let data = ImageUtils.jpegData(from: representative.crop, quality: 0.85) ?? Data()
            // 成员数量 = 去重后的照片数（同一人一图多脸只计一张），保序。
            var seen = Set<String>()
            var members: [String] = []
            for idx in indices {
                let id = samples[idx].identifier
                if seen.insert(id).inserted {
                    members.append(id)
                }
            }
            return FaceCluster(
                clusterId: UUID(),
                representativeImageData: data,
                memberAssetIdentifiers: members,
                assignedPersonName: nil
            )
        }
    }

    func buildEmbedding(from image: CGImage) async throws -> [Float]? {
        let recognizer = MLModelProvider.shared.faceRecognizer
        let detections: [FaceDetection] = (try? await recognizer.detectAndEmbed(UIImage(cgImage: image))) ?? []
        return detections.first?.embedding.vector
    }

    // MARK: - 私有：从原图按人脸框裁出代表头像

    /// 把 Vision 归一化人脸框（原点左下）转为像素框并适度外扩后裁剪。
    private static func cropFace(from image: CGImage, box: CGRect) -> CGImage? {
        let W = CGFloat(image.width)
        let H = CGFloat(image.height)
        let expand: CGFloat = 0.2  // 外扩 20% 保留额头与下巴

        var r = box
        r.origin.x = max(0, box.origin.x - box.width * expand / 2)
        r.origin.y = max(0, box.origin.y - box.height * expand / 2)
        r.size.width = min(1 - r.origin.x, box.width * (1 + expand))
        r.size.height = min(1 - r.origin.y, box.height * (1 + expand))

        // Vision 归一化坐标原点在左下 → CGContext/CGImage 原点在左上，需翻转 y。
        let pixelRect = CGRect(
            x: r.origin.x * W,
            y: (1 - r.origin.y - r.size.height) * H,
            width: r.size.width * W,
            height: r.size.height * H
        )
        return image.cropping(to: pixelRect)
    }
}

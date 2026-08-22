// PersonClusterViewModel.swift
// 人物组的读取与编辑（重命名、合并、置顶）。

import Combine
import Foundation
import UIKit

final class PersonClusterViewModel: ObservableObject {

    @Published var clusters: [PersonClusterValue] = []
    @Published var isLoading = false

    private let personRepo: PersonClusterRepository
    private let photoLibrary: PhotoLibraryManager

    init(personRepo: PersonClusterRepository, photoLibrary: PhotoLibraryManager) {
        self.personRepo = personRepo
        self.photoLibrary = photoLibrary
    }

    func reload() async {
        await MainActor.run { self.isLoading = true }
        let list = await personRepo.listClusters()
        await MainActor.run {
            self.clusters = list
            self.isLoading = false
        }
    }

    func rename(_ cluster: PersonClusterValue, name: String) async {
        try? await personRepo.rename(clusterID: cluster.clusterID, name: name)
        await reload()
    }

    func merge(_ source: PersonClusterValue, into target: PersonClusterValue) async {
        try? await personRepo.merge(sourceID: source.clusterID, targetID: target.clusterID)
        await reload()
    }

    func togglePin(_ cluster: PersonClusterValue) async {
        try? await personRepo.setPinned(clusterID: cluster.clusterID, pinned: !cluster.isPinned)
        await reload()
    }

    /// 某人物组的成员照片 localIdentifier。
    func memberLocalIdentifiers(for clusterID: String) async -> [String] {
        await personRepo.faces(forCluster: clusterID)
    }

    /// 加载某照片缩略图（用于人物组代表图 / 组内照片）。
    func loadImage(for localID: String, size: CGSize, completion: @escaping (UIImage?) -> Void) {
        guard let asset = photoLibrary.fetchAsset(localIdentifier: localID) else {
            completion(nil); return
        }
        photoLibrary.requestThumbnail(for: asset, size: size, completion: completion)
    }

    /// 加载人物组的人脸裁切头像——与人脉「相册聚类添加人物」同款视觉：
    /// 按代表照片中该人物的人脸框外扩 20% 裁切（Vision 归一化坐标，原点左下，裁切时翻转 y）。
    /// 无人脸框数据时回退为整图缩略图。
    func loadFaceCrop(for cluster: PersonClusterValue,
                      size: CGSize,
                      completion: @escaping (UIImage?) -> Void) {
        Task {
            guard let localID = cluster.representativeLocalIdentifier, !localID.isEmpty,
                  let asset = photoLibrary.fetchAsset(localIdentifier: localID) else {
                await MainActor.run { completion(nil) }
                return
            }
            let box = await personRepo.representativeFaceBox(forCluster: cluster.clusterID)
            await MainActor.run {
                photoLibrary.requestThumbnail(for: asset, size: size) { img in
                    guard let img else { completion(nil); return }
                    // 有人脸框 → 裁切；无（旧数据）→ 回退整图。
                    if let box, let cg = img.cgImage,
                       let crop = Self.cropFace(from: cg, box: box) {
                        completion(crop)
                    } else {
                        completion(img)
                    }
                }
            }
        }
    }

    /// 与人脉 LocalFaceClusterService.cropFace 相同的裁切算法：
    /// Vision 归一化人脸框（原点左下）外扩 20% 保留额头与下巴，
    /// 翻转 y 轴转为图像坐标（原点左上）后裁剪。
    static func cropFace(from image: CGImage, box: CGRect) -> UIImage? {
        let W = CGFloat(image.width)
        let H = CGFloat(image.height)
        let expand: CGFloat = 0.2

        var r = box
        r.origin.x = max(0, box.origin.x - box.width * expand / 2)
        r.origin.y = max(0, box.origin.y - box.height * expand / 2)
        r.size.width = min(1 - r.origin.x, box.width * (1 + expand))
        r.size.height = min(1 - r.origin.y, box.height * (1 + expand))

        let pixelRect = CGRect(
            x: r.origin.x * W,
            y: (1 - r.origin.y - r.size.height) * H,
            width: r.size.width * W,
            height: r.size.height * H
        )
        guard let cg = image.cropping(to: pixelRect) else { return nil }
        return UIImage(cgImage: cg)
    }
}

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
}

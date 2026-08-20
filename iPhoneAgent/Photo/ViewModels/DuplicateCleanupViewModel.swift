// DuplicateCleanupViewModel.swift
// 重复/相似分组的读取与批量删除。

import Combine
import Foundation
import Photos
import UIKit

final class DuplicateCleanupViewModel: ObservableObject {

    @Published var groups: [DuplicateGroupValue] = []
    @Published var isLoading: Bool = false

    private let duplicateRepo: DuplicateRepository
    private let photoLibrary: PhotoLibraryManager

    init(duplicateRepo: DuplicateRepository, photoLibrary: PhotoLibraryManager) {
        self.duplicateRepo = duplicateRepo
        self.photoLibrary = photoLibrary
    }

    func reload() async {
        await MainActor.run { self.isLoading = true }
        let list = await duplicateRepo.listGroups()
        await MainActor.run {
            self.groups = list
            self.isLoading = false
        }
    }

    /// 删除指定照片（经 Photos 框架真实删除，需二次确认由视图层负责）。
    func deletePhotos(_ ids: [String]) async {
        let assets = ids.compactMap { photoLibrary.fetchAsset(localIdentifier: $0) }
        guard !assets.isEmpty else { return }
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            photoLibrary.delete(assets) { _, _ in cont.resume() }
        }
        await reload()
    }

    func loadImage(for localID: String, size: CGSize, completion: @escaping (UIImage?) -> Void) {
        guard let asset = photoLibrary.fetchAsset(localIdentifier: localID) else {
            completion(nil); return
        }
        photoLibrary.requestThumbnail(for: asset, size: size, completion: completion)
    }
}

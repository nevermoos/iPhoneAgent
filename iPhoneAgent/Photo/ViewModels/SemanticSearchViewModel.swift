// SemanticSearchViewModel.swift
// 语义搜索页的 ViewModel：管理搜索状态、结果加载与缩略图缓存。

import SwiftUI
import Photos

final class SemanticSearchViewModel: ObservableObject {

    @Published var query: String = ""
    @Published var results: [SemanticSearchResult] = []
    @Published var isSearching: Bool = false
    @Published var hasSearched: Bool = false

    /// 是否启用语义搜索（Chinese-CLIP text encoder 可用时为 true）。
    var isEnabled: Bool { service.isAvailable }

    private let service: SemanticSearchService
    private let photoLibrary: PhotoLibraryManager
    /// 缩略图缓存（localIdentifier → UIImage），避免滚动时重复加载。
    private var thumbnailCache: [String: UIImage] = [:]
    private let cacheLock = NSLock()

    init(service: SemanticSearchService, photoLibrary: PhotoLibraryManager) {
        self.service = service
        self.photoLibrary = photoLibrary
    }

    /// 执行语义搜索（Chinese-CLIP 原生理解中文，任意描述均可）。
    func search() async {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            await MainActor.run {
                self.results = []
                self.hasSearched = false
            }
            return
        }
        await MainActor.run {
            self.isSearching = true
            self.hasSearched = true
        }
        let outcome = await service.search(trimmed, topK: 5)
        await MainActor.run {
            self.results = outcome.results
            self.isSearching = false
        }
    }

    /// 加载某张照片的缩略图（带缓存）。
    func thumbnail(for localIdentifier: String, size: CGSize = CGSize(width: 200, height: 200)) -> UIImage? {
        cacheLock.lock()
        let cached = thumbnailCache[localIdentifier]
        cacheLock.unlock()
        if let cached = cached { return cached }

        guard let asset = photoLibrary.fetchAsset(localIdentifier: localIdentifier) else { return nil }
        // requestThumbnail 是异步回调，这里同步返回 nil 并触发后台加载后刷新。
        photoLibrary.requestThumbnail(for: asset, size: size) { [weak self] image in
            guard let image = image else { return }
            self?.cacheLock.lock()
            self?.thumbnailCache[localIdentifier] = image
            self?.cacheLock.unlock()
            DispatchQueue.main.async {
                self?.objectWillChange.send()
            }
        }
        return nil
    }

    /// 提供搜索建议词（供用户快速尝试；Chinese-CLIP 原生支持中文，任意词都有效果）。
    let suggestions: [String] = [
        "黄昏的晚霞",
        "海边日落",
        "生日蛋糕",
        "城市夜景",
        "人物自拍",
        "美食",
        "猫咪",
        "雪景",
        "和朋友合影",
        "旅行风景",
    ]
}

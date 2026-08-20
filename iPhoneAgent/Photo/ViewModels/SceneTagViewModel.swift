// SceneTagViewModel.swift
// 场景标签的读取与搜索。

import Combine
import Foundation

final class SceneTagViewModel: ObservableObject {

    @Published var tags: [SceneTagValue] = []
    @Published var isLoading: Bool = false
    @Published var query: String = "" {
        didSet { Task { await search() } }
    }

    private let sceneRepo: SceneTagRepository

    init(sceneRepo: SceneTagRepository) {
        self.sceneRepo = sceneRepo
    }

    func reload() async {
        await MainActor.run { self.isLoading = true }
        let list = await sceneRepo.listTags()
        await MainActor.run {
            self.tags = list
            self.isLoading = false
        }
    }

    func search() async {
        let q = query
        let list = await sceneRepo.search(q)
        await MainActor.run { self.tags = list }
    }

    func photos(forTag tagID: String) async -> [String] {
        await sceneRepo.photos(forTag: tagID)
    }
}

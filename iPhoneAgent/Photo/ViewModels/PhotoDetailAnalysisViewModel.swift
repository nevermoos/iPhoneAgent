// PhotoDetailAnalysisViewModel.swift
// 单张照片的识别结果（场景标签、所属人物组）。

import Combine
import Foundation

final class PhotoDetailAnalysisViewModel: ObservableObject {

    @Published var analysis: PhotoAnalysisValue?
    /// 该照片所属的人物组（用 displayName 显示在详情页）。
    @Published var clusters: [PersonClusterValue] = []

    private let photoRepo: PhotoAnalysisRepository
    private let personRepo: PersonClusterRepository

    init(photoRepo: PhotoAnalysisRepository,
         personRepo: PersonClusterRepository = AppContainer.shared.personRepo) {
        self.photoRepo = photoRepo
        self.personRepo = personRepo
    }

    func load(_ localID: String) async {
        async let analysis = photoRepo.fetchAnalysis(for: localID)
        async let clusters = personRepo.clusters(forPhoto: localID)
        let (a, c) = await (analysis, clusters)
        await MainActor.run {
            self.analysis = a
            self.clusters = c
        }
    }
}

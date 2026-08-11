// iPhoneAgentTests
// 测试替身：在内存中返回固定数据，避免依赖真机 HealthKit / PhotoKit / Vision。

import Foundation
@testable import iPhoneAgent

final class MockHealthService: HealthServicing, @unchecked Sendable {
    var stepsToReturn: Double = 8200
    var hrToReturn: [HeartRateSample] = [
        HeartRateSample(bpm: 72, date: Date()),
        HeartRateSample(bpm: 75, date: Date())
    ]
    var authorizeCalled = false

    func requestAuthorization() async throws { authorizeCalled = true }
    func fetchSteps(in interval: DateInterval) async throws -> Double { stepsToReturn }
    func fetchHeartRate(in interval: DateInterval) async throws -> [HeartRateSample] { hrToReturn }
}

final class MockPhotoService: PhotoServicing, @unchecked Sendable {
    var assetsToReturn: [PhotoAsset] = [
        PhotoAsset(localIdentifier: "mock-1", creationDate: Date(), pixelWidth: 100, pixelHeight: 100)
    ]
    var dataToReturn: Data = Data([0x89, 0x50, 0x4E, 0x47]) // 伪 PNG 头

    func requestAuthorization() async throws {}
    func fetchPhotos(on date: Date, limit: Int) async throws -> [PhotoAsset] { assetsToReturn }
    func exportData(_ asset: PhotoAsset) async throws -> Data { dataToReturn }
}

final class MockVisionService: VisionServicing, @unchecked Sendable {
    var classifications: [SceneClassification] = [SceneClassification(label: "sunset", confidence: 0.91)]

    func classifyScene(imageData: Data) async throws -> [SceneClassification] { classifications }
    func recognizeText(imageData: Data) async throws -> [String] { [] }
}

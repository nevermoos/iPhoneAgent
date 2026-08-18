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
    func fetchRestingHeartRate(in interval: DateInterval) async throws -> Double? { 70 }
    func fetchActiveEnergy(in interval: DateInterval) async throws -> Double? { 320 }
    func fetchWorkouts(in interval: DateInterval) async throws -> [WorkoutSummary] {
        [WorkoutSummary(activity: "跑步", distanceKm: 5.2, energyKcal: 410, durationMin: 32, startDate: Date())]
    }
    func fetchSleep(in interval: DateInterval) async throws -> SleepSummary? {
        SleepSummary(totalHours: 7.2,
                     bedtime: Calendar.current.date(byAdding: .hour, value: -8, to: Date()),
                     wakeTime: Date())
    }
    func fetchHealthSnapshot(days: Int) async throws -> HealthSnapshot {
        HealthSnapshot(startDate: Date(), endDate: Date(), steps: stepsToReturn,
                       avgHeartRate: 73, restingHeartRate: 70, activeEnergyKcal: 320,
                       workouts: [], sleep: nil)
    }
}

final class MockPhotoService: PhotoServicing, @unchecked Sendable {
    var assetsToReturn: [PhotoAsset] = [
        PhotoAsset(localIdentifier: "mock-1", creationDate: Date(), pixelWidth: 100, pixelHeight: 100)
    ]
    var dataToReturn: Data = Data([0x89, 0x50, 0x4E, 0x47]) // 伪 PNG 头

    func requestAuthorization() async throws {}
    func fetchPhotos(on date: Date, limit: Int) async throws -> [PhotoAsset] { assetsToReturn }
    func fetchPhotos(in interval: DateInterval, limit: Int) async throws -> [PhotoAsset] { assetsToReturn }
    func countPhotos(in interval: DateInterval) async throws -> Int { assetsToReturn.count }
    func exportData(_ asset: PhotoAsset) async throws -> Data { dataToReturn }
}

final class MockVisionService: VisionServicing, @unchecked Sendable {
    var classifications: [SceneClassification] = [SceneClassification(label: "sunset", confidence: 0.91)]

    func classifyScene(imageData: Data) async throws -> [SceneClassification] { classifications }
    func recognizeText(imageData: Data) async throws -> [String] { [] }
}

final class MockLocationService: LocationServicing, @unchecked Sendable {
    var placeToReturn = LocationSnapshot(place: "北京市", latitude: 39.9042, longitude: 116.4074, authStatus: "authorizedWhenInUse")
    var authorizeCalled = false

    func requestAuthorization() async throws { authorizeCalled = true }
    func fetchCurrentPlace() async throws -> LocationSnapshot { placeToReturn }
}

// iPhoneAgent · Services Layer
// 健康数据读取（HealthKit）：步数（按天聚合）、心率（样本）。

import Foundation
import HealthKit

struct HeartRateSample: Sendable {
    let bpm: Double
    let date: Date
}

protocol HealthServicing: Sendable {
    func requestAuthorization() async throws
    func fetchSteps(in interval: DateInterval) async throws -> Double
    func fetchHeartRate(in interval: DateInterval) async throws -> [HeartRateSample]
}

final class HealthService: HealthServicing {
    private let store = HKHealthStore()

    func requestAuthorization() async throws {
        guard HKHealthStore.isHealthDataAvailable() else {
            throw AgentError.healthDataUnavailable
        }
        guard let steps = HKObjectType.quantityType(forIdentifier: .stepCount),
              let hr = HKObjectType.quantityType(forIdentifier: .heartRate) else {
            throw AgentError.healthDataUnavailable
        }
        let types: Set<HKObjectType> = [steps, hr]
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            store.requestAuthorization(toShare: [], read: types) { ok, err in
                if let err {
                    cont.resume(throwing: AgentError.permissionDenied(err.localizedDescription))
                } else if !ok {
                    cont.resume(throwing: AgentError.permissionDenied("用户拒绝了健康数据授权"))
                } else {
                    cont.resume()
                }
            }
        }
    }

    func fetchSteps(in interval: DateInterval) async throws -> Double {
        guard let q = HKQuantityType.quantityType(forIdentifier: .stepCount) else {
            throw AgentError.healthDataUnavailable
        }
        return try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Double, Error>) in
            let predicate = HKQuery.predicateForSamples(
                withStart: interval.start, end: interval.end, options: [.strictStartDate]
            )
            let query = HKStatisticsCollectionQuery(
                quantityType: q,
                quantitySamplePredicate: predicate,
                options: .cumulativeSum,
                anchorDate: interval.start,
                intervalComponents: DateComponents(day: 1)
            )
            query.initialResultsHandler = { _, collection, err in
                if let err {
                    cont.resume(throwing: AgentError.toolExecutionFailed(err.localizedDescription))
                    return
                }
                var total: Double = 0
                collection?.enumerateStatistics(from: interval.start, to: interval.end) { stat, _ in
                    if let sum = stat.sumQuantity() {
                        total += sum.doubleValue(for: .count())
                    }
                }
                cont.resume(returning: total)
            }
            store.execute(query)
        }
    }

    func fetchHeartRate(in interval: DateInterval) async throws -> [HeartRateSample] {
        guard let q = HKQuantityType.quantityType(forIdentifier: .heartRate) else {
            throw AgentError.healthDataUnavailable
        }
        let unit = HKUnit.count().unitDivided(by: .minute())
        return try await withCheckedThrowingContinuation { (cont: CheckedContinuation<[HeartRateSample], Error>) in
            let predicate = HKQuery.predicateForSamples(
                withStart: interval.start, end: interval.end, options: [.strictStartDate]
            )
            let sort = NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)
            let query = HKSampleQuery(
                sampleType: q, predicate: predicate, limit: HKObjectQueryNoLimit,
                sortDescriptors: [sort]
            ) { _, samples, err in
                if let err {
                    cont.resume(throwing: AgentError.toolExecutionFailed(err.localizedDescription))
                    return
                }
                let arr = (samples as? [HKQuantitySample] ?? []).map {
                    HeartRateSample(bpm: $0.quantity.doubleValue(for: unit), date: $0.startDate)
                }
                cont.resume(returning: arr)
            }
            store.execute(query)
        }
    }
}

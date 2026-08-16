// iPhoneAgent · Services Layer
// 健康数据读取（HealthKit）：步数、心率、静息心率、活动能量、锻炼（ workout ）、睡眠。

import Foundation
import HealthKit

struct HeartRateSample: Sendable {
    let bpm: Double
    let date: Date
}

/// 单次锻炼的汇总（单位已换算为常用单位）。
struct WorkoutSummary: Sendable {
    let activity: String        // 运动类型（中文名）
    let distanceKm: Double?     // 距离（公里）
    let energyKcal: Double?     // 消耗（千卡）
    let durationMin: Double     // 时长（分钟）
    let startDate: Date
}

/// 睡眠汇总（按查询区间累计）。
struct SleepSummary: Sendable {
    let totalHours: Double
    let bedtime: Date?
    let wakeTime: Date?
}

/// 一段时间内的健康快照，便于一次性把真实数据回填给本地模型。
struct HealthSnapshot: Sendable {
    let startDate: Date
    let endDate: Date
    let steps: Double
    let avgHeartRate: Double?
    let restingHeartRate: Double?
    let activeEnergyKcal: Double?
    let workouts: [WorkoutSummary]
    let sleep: SleepSummary?

    var isEmpty: Bool {
        steps <= 0 && (activeEnergyKcal ?? 0) <= 0 && workouts.isEmpty
    }
}

protocol HealthServicing: Sendable {
    func requestAuthorization() async throws
    func fetchSteps(in interval: DateInterval) async throws -> Double
    func fetchHeartRate(in interval: DateInterval) async throws -> [HeartRateSample]
    func fetchRestingHeartRate(in interval: DateInterval) async throws -> Double?
    func fetchActiveEnergy(in interval: DateInterval) async throws -> Double?
    func fetchWorkouts(in interval: DateInterval) async throws -> [WorkoutSummary]
    func fetchSleep(in interval: DateInterval) async throws -> SleepSummary?
    /// 汇总最近 days 天的健康数据（含步数/心率/活动能量/锻炼/睡眠）。
    func fetchHealthSnapshot(days: Int) async throws -> HealthSnapshot
}

final class HealthService: HealthServicing {
    private let store = HKHealthStore()

    func requestAuthorization() async throws {
        guard HKHealthStore.isHealthDataAvailable() else {
            throw AgentError.healthDataUnavailable
        }
        var typesToRead = Set<HKObjectType>()
        let stepQ = HKQuantityType.quantityType(forIdentifier: .stepCount)
        let hrQ = HKQuantityType.quantityType(forIdentifier: .heartRate)
        let rhrQ = HKQuantityType.quantityType(forIdentifier: .restingHeartRate)
        let aeQ = HKQuantityType.quantityType(forIdentifier: .activeEnergyBurned)
        let flightsQ = HKQuantityType.quantityType(forIdentifier: .flightsClimbed)
        let workoutT = HKObjectType.workoutType()
        let sleepT = HKObjectType.categoryType(forIdentifier: .sleepAnalysis)
        for t in [stepQ, hrQ, rhrQ, aeQ, flightsQ, workoutT, sleepT] where t != nil {
            typesToRead.insert(t!)
        }
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            store.requestAuthorization(toShare: [], read: typesToRead) { ok, err in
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
        (try? await sumQuantity(.stepCount, in: interval, unit: .count())) ?? 0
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

    func fetchRestingHeartRate(in interval: DateInterval) async throws -> Double? {
        try await averageQuantity(.restingHeartRate, in: interval, unit: .count().unitDivided(by: .minute()))
    }

    func fetchActiveEnergy(in interval: DateInterval) async throws -> Double? {
        try await sumQuantity(.activeEnergyBurned, in: interval, unit: .kilocalorie())
    }

    func fetchWorkouts(in interval: DateInterval) async throws -> [WorkoutSummary] {
        guard HKHealthStore.isHealthDataAvailable() else { throw AgentError.healthDataUnavailable }
        return try await withCheckedThrowingContinuation { (cont: CheckedContinuation<[WorkoutSummary], Error>) in
            let predicate = HKQuery.predicateForSamples(
                withStart: interval.start, end: interval.end, options: [.strictStartDate]
            )
            let sort = NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: false)
            let query = HKSampleQuery(
                sampleType: .workoutType(), predicate: predicate, limit: 100,
                sortDescriptors: [sort]
            ) { _, samples, err in
                if let err {
                    cont.resume(throwing: AgentError.toolExecutionFailed(err.localizedDescription))
                    return
                }
                let arr = (samples as? [HKWorkout] ?? []).map { w in
                    WorkoutSummary(
                        activity: Self.workoutName(w.workoutActivityType),
                        distanceKm: w.totalDistance?.doubleValue(for: .meterUnit(with: .kilo)),
                        energyKcal: w.totalEnergyBurned?.doubleValue(for: .kilocalorie()),
                        durationMin: w.duration / 60,
                        startDate: w.startDate
                    )
                }
                cont.resume(returning: arr)
            }
            store.execute(query)
        }
    }

    func fetchSleep(in interval: DateInterval) async throws -> SleepSummary? {
        guard let t = HKObjectType.categoryType(forIdentifier: .sleepAnalysis) else {
            throw AgentError.healthDataUnavailable
        }
        return try await withCheckedThrowingContinuation { (cont: CheckedContinuation<SleepSummary?, Error>) in
            let predicate = HKQuery.predicateForSamples(
                withStart: interval.start, end: interval.end, options: [.strictStartDate]
            )
            let sort = NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)
            let query = HKSampleQuery(
                sampleType: t, predicate: predicate, limit: HKObjectQueryNoLimit,
                sortDescriptors: [sort]
            ) { _, samples, err in
                if let err {
                    cont.resume(throwing: AgentError.toolExecutionFailed(err.localizedDescription))
                    return
                }
                let cats = (samples as? [HKCategorySample] ?? [])
                var total: TimeInterval = 0
                var bed: Date?, wake: Date?
                for s in cats {
                    total += s.endDate.timeIntervalSince(s.startDate)
                    if bed == nil { bed = s.startDate }
                    wake = s.endDate
                }
                if total <= 0 { cont.resume(returning: nil); return }
                cont.resume(returning: SleepSummary(
                    totalHours: total / 3600, bedtime: bed, wakeTime: wake
                ))
            }
            store.execute(query)
        }
    }

    func fetchHealthSnapshot(days: Int = 7) async throws -> HealthSnapshot {
        let cal = Calendar.current
        let endDate = Date()
        let start = cal.date(byAdding: .day, value: -(max(1, days) - 1), to: cal.startOfDay(for: endDate)) ?? endDate
        let interval = DateInterval(start: start, end: endDate)

        async let steps = fetchSteps(in: interval)
        async let resting = fetchRestingHeartRate(in: interval)
        async let active = fetchActiveEnergy(in: interval)
        async let workouts = fetchWorkouts(in: interval)
        async let sleep = fetchSleep(in: interval)
        let hrSamples = try? await fetchHeartRate(in: interval)
        let avgHR: Double?
        if let hrSamples, !hrSamples.isEmpty {
            avgHR = hrSamples.map(\.bpm).reduce(0, +) / Double(hrSamples.count)
        } else {
            avgHR = nil
        }

        return HealthSnapshot(
            startDate: start, endDate: endDate,
            steps: try await steps,
            avgHeartRate: avgHR,
            restingHeartRate: try? await resting,
            activeEnergyKcal: try? await active,
            workouts: try await workouts,
            sleep: try? await sleep
        )
    }

    // MARK: - 私有

    private func sumQuantity(_ id: HKQuantityTypeIdentifier, in interval: DateInterval, unit: HKUnit) async throws -> Double? {
        guard let q = HKQuantityType.quantityType(forIdentifier: id) else {
            throw AgentError.healthDataUnavailable
        }
        return try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Double?, Error>) in
            let predicate = HKQuery.predicateForSamples(
                withStart: interval.start, end: interval.end, options: [.strictStartDate]
            )
            let query = HKStatisticsQuery(
                quantityType: q, quantitySamplePredicate: predicate,
                options: .cumulativeSum
            ) { _, stats, err in
                if let err { cont.resume(throwing: AgentError.toolExecutionFailed(err.localizedDescription)); return }
                if let sum = stats?.sumQuantity() { cont.resume(returning: sum.doubleValue(for: unit)) }
                else { cont.resume(returning: nil) }
            }
            store.execute(query)
        }
    }

    private func averageQuantity(_ id: HKQuantityTypeIdentifier, in interval: DateInterval, unit: HKUnit) async throws -> Double? {
        guard let q = HKQuantityType.quantityType(forIdentifier: id) else {
            throw AgentError.healthDataUnavailable
        }
        return try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Double?, Error>) in
            let predicate = HKQuery.predicateForSamples(
                withStart: interval.start, end: interval.end, options: [.strictStartDate]
            )
            let query = HKStatisticsQuery(
                quantityType: q, quantitySamplePredicate: predicate,
                options: .discreteAverage
            ) { _, stats, err in
                if let err { cont.resume(throwing: AgentError.toolExecutionFailed(err.localizedDescription)); return }
                if let avg = stats?.averageQuantity() { cont.resume(returning: avg.doubleValue(for: unit)) }
                else { cont.resume(returning: nil) }
            }
            store.execute(query)
        }
    }

    /// 将 HKWorkoutActivityType 映射为中文名称（覆盖常见类型，未知类型回退为“运动”）。
    private static func workoutName(_ type: HKWorkoutActivityType) -> String {
        switch type {
        case .running: return "跑步"
        case .walking: return "步行"
        case .cycling: return "骑行"
        case .swimming: return "游泳"
        case .hiking: return "徒步"
        case .yoga: return "瑜伽"
        case .dance: return "舞蹈"
        case .traditionalStrengthTraining, .functionalStrengthTraining: return "力量训练"
        case .highIntensityIntervalTraining: return "高强度间歇"
        case .elliptical: return "椭圆机"
        case .rowing: return "划船"
        case .stairClimbing: return "爬楼"
        case .coreTraining: return "核心训练"
        case .pilates: return "普拉提"
        case .jumpRope: return "跳绳"
        case .soccer, .basketball, .tennis, .boxing, .martialArts: return "球类/对抗运动"
        @unknown default: return "运动"
        }
    }
}

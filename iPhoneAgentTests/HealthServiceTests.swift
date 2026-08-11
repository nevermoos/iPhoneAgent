// iPhoneAgentTests
// 健康服务单测：验证类可实例化并遵循协议。
//
// 说明：HealthService 的真实查询依赖 HealthKit，需在真机 / 模拟器且已授权的情况下运行；
// 本测试不调用真实查询（避免测试挂起或依赖设备），仅校验其依赖的日期区间逻辑
// （与业务层共享 DateIntervalSpec）以及值类型构造。

import XCTest
@testable import iPhoneAgent

final class HealthServiceTests: XCTestCase {

    func testInstantiatesAndConforms() {
        let svc = HealthService()
        XCTAssertTrue(svc is HealthServicing, "HealthService 应遵循 HealthServicing")
    }

    func testHeartRateSampleIsSendableValue() {
        let s = HeartRateSample(bpm: 70, date: Date())
        XCTAssertEqual(s.bpm, 70)
    }

    /// 验证 fetch 前使用的“昨天”区间构造正确（与 HealthTool 共享逻辑）。
    func testYesterdayIntervalCoversPreviousDay() {
        let iv = DateIntervalSpec.interval(for: .yesterday)
        let cal = Calendar.current
        XCTAssertEqual(cal.component(.day, from: iv.start),
                       cal.component(.day, from: iv.end) - 1,
                       "开始日应为结束日的前一天")
        XCTAssertGreaterThan(iv.duration, 0)
    }
}

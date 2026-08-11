// iPhoneAgentTests
// 意图解析（规则式，确定性）与日期规约的单测：纯逻辑、无需设备。

import XCTest
@testable import iPhoneAgent

final class IntentTests: XCTestCase {
    private let parser = IntentParser()

    // MARK: - 健康意图

    func testParseStepsYesterday() {
        let intent = parser.parse("分析我昨天的步数")
        guard case .analyzeHealth(let metrics, let date) = intent else {
            XCTFail("应为健康意图，实际 \(intent)"); return
        }
        XCTAssertEqual(metrics, [.steps])
        XCTAssertEqual(date, .yesterday)
    }

    func testParseHeartRateToday() {
        let intent = parser.parse("查看今天的心率")
        guard case .analyzeHealth(let metrics, let date) = intent else {
            XCTFail("应为健康意图，实际 \(intent)"); return
        }
        XCTAssertTrue(metrics.contains(.heartRate))
        XCTAssertEqual(date, .today)
    }

    func testParseHealthWithoutMetricFallsBackToBoth() {
        let intent = parser.parse("看看我的健康数据")
        guard case .analyzeHealth(let metrics, _) = intent else {
            XCTFail("应为健康意图，实际 \(intent)"); return
        }
        XCTAssertEqual(metrics, [.steps, .heartRate])
    }

    // MARK: - 照片意图

    func testParseFindPhotoCNDate() {
        let intent = parser.parse("找 6月1日的日落照片")
        guard case .findPhoto(let date, let analyze) = intent else {
            XCTFail("应为照片意图，实际 \(intent)"); return
        }
        XCTAssertTrue(analyze)
        guard case .specific(let d) = date else { XCTFail("应为具体日期"); return }
        let comps = Calendar.current.dateComponents([.month, .day], from: d)
        XCTAssertEqual(comps.month, 6)
        XCTAssertEqual(comps.day, 1)
    }

    func testParseFindPhotoISODate() {
        let intent = parser.parse("分析 2024-05-20 的照片")
        guard case .findPhoto(let date, _) = intent else {
            XCTFail("应为照片意图，实际 \(intent)"); return
        }
        guard case .specific(let d) = date else { XCTFail("应为具体日期"); return }
        let comps = Calendar.current.dateComponents([.year, .month, .day], from: d)
        XCTAssertEqual(comps.year, 2024)
        XCTAssertEqual(comps.month, 5)
        XCTAssertEqual(comps.day, 20)
    }

    func testParseFindPhotoSlashDate() {
        let intent = parser.parse("找 5/20 拍的照片")
        guard case .findPhoto(let date, _) = intent else {
            XCTFail("应为照片意图，实际 \(intent)"); return
        }
        guard case .specific(let d) = date else { XCTFail("应为具体日期"); return }
        let comps = Calendar.current.dateComponents([.month, .day], from: d)
        XCTAssertEqual(comps.month, 5)
        XCTAssertEqual(comps.day, 20)
    }

    // MARK: - 自由对话

    func testParseFreeChat() {
        let intent = parser.parse("你好，今天天气不错")
        XCTAssertEqual(intent, .freeChat)
    }

    // MARK: - 日期规约

    func testDateIntervalTodayIsOneDay() {
        let iv = DateIntervalSpec.interval(for: .today)
        XCTAssertGreaterThan(iv.duration, 0)
        XCTAssertLessThanOrEqual(iv.duration, 86400 + 2)
        XCTAssertLessThan(iv.start, iv.end)
    }

    func testDateIntervalYesterdayEndsAtStartOfToday() {
        let iv = DateIntervalSpec.interval(for: .yesterday)
        let startOfToday = Calendar.current.startOfDay(for: Date())
        XCTAssertEqual(iv.end, startOfToday)
        XCTAssertLessThan(iv.start, iv.end)
    }

    func testDateLabelLocalization() {
        XCTAssertEqual(DateIntervalSpec.label(for: .today), "今天")
        XCTAssertEqual(DateIntervalSpec.label(for: .yesterday), "昨天")
        XCTAssertEqual(DateIntervalSpec.label(for: .thisWeek), "本周")
    }
}

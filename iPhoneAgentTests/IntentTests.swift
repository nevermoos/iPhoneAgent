// iPhoneAgentTests
// 意图解析（规则式，确定性）与日期规约的单测：纯逻辑、无需设备。

import XCTest
@testable import iPhoneAgent

final class IntentTests: XCTestCase {
    private let parser = IntentParser()

    // MARK: - 健康意图

    func testParseStepsToday() {
        let intent = parser.parse("分析我今天的步数")
        guard case .analyzeHealth(let metrics, let date) = intent else {
            XCTFail("应为健康意图，实际 \(intent)"); return
        }
        XCTAssertTrue(metrics.contains(.steps))
        XCTAssertEqual(date, .today)
    }

    func testParseHeartRateToday() {
        let intent = parser.parse("查看今天的心率")
        guard case .analyzeHealth(let metrics, let date) = intent else {
            XCTFail("应为健康意图，实际 \(intent)"); return
        }
        XCTAssertTrue(metrics.contains(.heartRate))
        XCTAssertEqual(date, .today)
    }

    func testParseHealthWithoutMetricFallsBackToAll() {
        let intent = parser.parse("看看我的健康数据")
        guard case .analyzeHealth(let metrics, _) = intent else {
            XCTFail("应为健康意图，实际 \(intent)"); return
        }
        XCTAssertEqual(metrics, [.steps, .heartRate, .activeEnergy])
    }

    // MARK: - 照片意图

    func testParseFindPhotoAnalyzeFlag() {
        let intent = parser.parse("找我的日落照片并分析")
        guard case .findPhoto(_, let analyze) = intent else {
            XCTFail("应为照片意图，实际 \(intent)"); return
        }
        XCTAssertTrue(analyze)
    }

    func testParseFindPhotoOnlySearch() {
        let intent = parser.parse("只找今天的照片")
        guard case .findPhoto(let date, let analyze) = intent else {
            XCTFail("应为照片意图，实际 \(intent)"); return
        }
        XCTAssertFalse(analyze)
        XCTAssertEqual(date, .today)
    }

    // MARK: - 自由对话

    func testParseFreeChat() {
        let intent = parser.parse("你好，今天天气不错")
        XCTAssertEqual(intent, .freeChat)
    }

    // MARK: - 日期规约

    func testDateIntervalTodayIsWithinOneDay() {
        let iv = DateSpec.today.toInterval()
        XCTAssertGreaterThan(iv.duration, 0)
        XCTAssertLessThanOrEqual(iv.duration, 86400 + 2)
        XCTAssertLessThan(iv.start, iv.end)
    }

    func testDateIntervalYesterdayEndsAtStartOfToday() {
        let iv = DateSpec.yesterday.toInterval()
        let startOfToday = Calendar.current.startOfDay(for: Date())
        XCTAssertEqual(iv.end, startOfToday)
        XCTAssertLessThan(iv.start, iv.end)
    }

    func testDateLabelLocalization() {
        XCTAssertEqual(DateSpec.today.label, "今天")
        XCTAssertEqual(DateSpec.yesterday.label, "昨天")
        XCTAssertEqual(DateSpec.thisWeek.label, "本周")
    }
}

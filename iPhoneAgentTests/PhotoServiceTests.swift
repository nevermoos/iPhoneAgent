// iPhoneAgentTests
// 照片 / 视觉服务单测：验证类可实例化并遵循协议；真实 PhotoKit 检索需真机 + 授权。
// 另校验 VisionService 对空数据的守卫逻辑（应抛 AgentError）。

import XCTest
@testable import iPhoneAgent

final class PhotoServiceTests: XCTestCase {

    func testPhotoServiceInstantiatesAndConforms() {
        let svc = PhotoService()
        XCTAssertTrue(svc is PhotoServicing, "PhotoService 应遵循 PhotoServicing")
    }

    func testVisionServiceGuardsEmptyData() async {
        let vision = VisionService()

        do {
            _ = try await vision.classifyScene(imageData: Data())
            XCTFail("空图像数据应抛错")
        } catch {
            XCTAssertTrue(error is AgentError, "应抛 AgentError，实际 \(error)")
        }

        do {
            _ = try await vision.recognizeText(imageData: Data())
            XCTFail("空图像数据应抛错")
        } catch {
            XCTAssertTrue(error is AgentError, "应抛 AgentError，实际 \(error)")
        }
    }

    /// 校验照片流程依赖的“今天”区间构造正确（与 PhotoTool 共享逻辑）。
    func testTodayIntervalIsOneDay() {
        let iv = DateIntervalSpec.interval(for: .today)
        XCTAssertGreaterThan(iv.duration, 0)
        XCTAssertLessThanOrEqual(iv.duration, 86400 + 2)
        XCTAssertLessThan(iv.start, iv.end)
    }
}

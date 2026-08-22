// ChineseCLIPSmokeTests.swift
// Chinese-CLIP 端侧链路冒烟测试：在真实 App Bundle 里加载两个 CoreML 模型 + 中文词表，
// 验证文本编码、图像编码与跨模态语义方向（防止「模型能编译但运行时加载失败/输出垃圾」）。

import XCTest
import UIKit
@testable import iPhoneAgent

final class ChineseCLIPSmokeTests: XCTestCase {

    /// 合成一张「蓝天 + 绿草地 + 太阳」测试图（与转换脚本验证用图一致）。
    private func makeSyntheticImage() -> UIImage {
        let size = CGSize(width: 224, height: 224)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { ctx in
            UIColor(red: 80/255, green: 140/255, blue: 235/255, alpha: 1).setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 224, height: 140))          // 蓝天
            UIColor(red: 60/255, green: 160/255, blue: 70/255, alpha: 1).setFill()
            ctx.fill(CGRect(x: 0, y: 140, width: 224, height: 84))         // 绿地
            UIColor(red: 1, green: 220/255, blue: 60/255, alpha: 1).setFill()
            ctx.fill(CGRect(x: 160, y: 20, width: 50, height: 50))         // 太阳
        }
    }

    func testTextEncoderLoadsAndEncodesChinese() async throws {
        let encoder = try XCTUnwrap(ChineseCLIPTextEncoder(), "Chinese-CLIP text 模型或词表加载失败")
        let catEmb = await encoder.encode("一张猫的照片")
        let cat2Emb = await encoder.encode("猫咪照片")
        let carEmb = await encoder.encode("一张汽车的照片")
        let cat = try XCTUnwrap(catEmb)
        let cat2 = try XCTUnwrap(cat2Emb)
        let car = try XCTUnwrap(carEmb)

        XCTAssertEqual(cat.vector.count, 512)
        // L2 归一化：模长 ≈ 1。
        let norm = sqrt(cat.vector.reduce(Float(0)) { $0 + $1 * $1 })
        XCTAssertEqual(norm, 1, accuracy: 0.01)
        // 语义方向：近义 > 无关。
        let simRelated = cat.cosine(to: cat2)
        let simUnrelated = cat.cosine(to: car)
        XCTAssertGreaterThan(simRelated, simUnrelated, "中文语义方向错误：猫 vs 猫咪 应高于 猫 vs 汽车")
    }

    func testTextEncoderBatchMatchesSingle() async throws {
        let encoder = try XCTUnwrap(ChineseCLIPTextEncoder())
        let texts = ["海边日落", "城市夜景", "生日蛋糕"]
        let batch = await encoder.encodeBatch(texts)
        XCTAssertEqual(batch.count, 3)
        for (i, text) in texts.enumerated() {
            let singleEmb = await encoder.encode(text)
            let b = try XCTUnwrap(batch[i])
            let s = try XCTUnwrap(singleEmb)
            // 批量与单条结果一致（同一模型同一输入）。
            XCTAssertGreaterThan(b.cosine(to: s), 0.999, "批量编码与单条编码不一致: \(text)")
        }
    }

    func testImageEncoderLoadsAndCrossModalWorks() async throws {
        let encoder = try XCTUnwrap(ChineseCLIPImageEncoder(), "Chinese-CLIP image 模型加载失败")
        let image = makeSyntheticImage()
        let imgEmbRaw = await encoder.encode(image)
        let imgEmb = try XCTUnwrap(imgEmbRaw)
        XCTAssertEqual(imgEmb.vector.count, 512)

        // 跨模态方向：合成蓝天绿地图 与「草地/天空」的相似度应高于「汽车/美食」。
        let text = try XCTUnwrap(ChineseCLIPTextEncoder())
        let grassRaw = await text.encode("绿色的草地")
        let carRaw = await text.encode("一张汽车的照片")
        let foodRaw = await text.encode("一张美食照片")
        let grass = try XCTUnwrap(grassRaw)
        let car = try XCTUnwrap(carRaw)
        let food = try XCTUnwrap(foodRaw)
        XCTAssertGreaterThan(imgEmb.cosine(to: grass), imgEmb.cosine(to: car), "跨模态语义方向错误（草地 vs 汽车）")
        XCTAssertGreaterThan(imgEmb.cosine(to: grass), imgEmb.cosine(to: food), "跨模态语义方向错误（草地 vs 美食）")
    }

    func testSceneClassifierInitializes() {
        // 批量预计算 60 个中文 tag embedding 成功即视为可用。
        let classifier = CLIPSceneClassifier()
        XCTAssertNotNil(classifier, "CLIPSceneClassifier 初始化失败（批量 tag 预计算异常）")
        XCTAssertEqual(classifier?.isAvailable, true)
    }
}

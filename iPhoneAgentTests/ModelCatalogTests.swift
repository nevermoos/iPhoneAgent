// iPhoneAgentTests
// 模型目录静态数据正确性单测。

import XCTest
@testable import iPhoneAgent

final class ModelCatalogTests: XCTestCase {
    func testCatalogStaticData() {
        XCTAssertEqual(ModelCatalog.all.count, 6)
        XCTAssertEqual(ModelCatalog.gemmaModels.count, 2)
        XCTAssertEqual(ModelCatalog.qwenModels.count, 4)

        let e2b = ModelCatalog.e2b
        XCTAssertEqual(e2b.provider, .gemma)
        XCTAssertEqual(e2b.id, "gemma-4-e2b-4bit")
        XCTAssertEqual(e2b.repo, "mlx-community/gemma-4-e2b-4bit")
        XCTAssertEqual(e2b.sizeBytes, 2_500_000_000)

        let e4b = ModelCatalog.e4b
        XCTAssertEqual(e4b.provider, .gemma)
        XCTAssertEqual(e4b.id, "gemma-4-e4b-4bit")
        XCTAssertEqual(e4b.repo, "mlx-community/gemma-4-e4b-4bit")
        XCTAssertEqual(e4b.sizeBytes, 3_600_000_000)

        let qwen06 = ModelCatalog.qwen06
        XCTAssertEqual(qwen06.provider, .qwen)
        XCTAssertEqual(qwen06.id, "Qwen3-0.6B-4bit")
        XCTAssertEqual(qwen06.repo, "mlx-community/Qwen3-0.6B-4bit")
        XCTAssertEqual(qwen06.sizeBytes, 335_000_000)

        let qwen17 = ModelCatalog.qwen17
        XCTAssertEqual(qwen17.provider, .qwen)
        XCTAssertEqual(qwen17.id, "Qwen3-1.7B-4bit")
        XCTAssertEqual(qwen17.sizeBytes, 968_000_000)

        let qwen4 = ModelCatalog.qwen4
        XCTAssertEqual(qwen4.provider, .qwen)
        XCTAssertEqual(qwen4.id, "Qwen3-4B-4bit")
        XCTAssertEqual(qwen4.sizeBytes, 2_400_000_000)

        let qwen35 = ModelCatalog.qwen35
        XCTAssertEqual(qwen35.provider, .qwen)
        XCTAssertEqual(qwen35.id, "Qwen3.5-4B-MLX-4bit")
        XCTAssertEqual(qwen35.sizeBytes, 3_060_000_000)
    }

    func testModelIDFromRepo() {
        XCTAssertEqual(ModelCatalog.modelID(for: "mlx-community/gemma-4-e4b-4bit"), "gemma-4-e4b-4bit")
        XCTAssertEqual(ModelCatalog.modelID(for: "google/gemma-4"), "gemma-4")
        XCTAssertEqual(ModelCatalog.modelID(for: "mlx-community/Qwen3-0.6B-4bit"), "Qwen3-0.6B-4bit")
    }

    func testAllItemsHaveValidURLs() {
        for item in ModelCatalog.all {
            XCTAssertNotNil(item.repoURL)
            XCTAssertNotNil(item.collectionURL)
        }
    }
}

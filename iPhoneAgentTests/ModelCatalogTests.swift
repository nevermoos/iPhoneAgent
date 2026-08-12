// iPhoneAgentTests
// 模型目录静态数据正确性单测。

import XCTest
@testable import iPhoneAgent

final class ModelCatalogTests: XCTestCase {
    func testCatalogStaticData() {
        XCTAssertEqual(ModelCatalog.all.count, 2)
        let e2b = ModelCatalog.e2b
        let e4b = ModelCatalog.e4b
        XCTAssertEqual(e2b.id, "gemma-4-e2b-4bit")
        XCTAssertEqual(e2b.repo, "mlx-community/gemma-4-e2b-4bit")
        XCTAssertEqual(e2b.sizeBytes, 2_500_000_000)
        XCTAssertEqual(e4b.id, "gemma-4-e4b-4bit")
        XCTAssertEqual(e4b.repo, "mlx-community/gemma-4-e4b-4bit")
        XCTAssertEqual(e4b.sizeBytes, 3_600_000_000)
    }

    func testModelIDFromRepo() {
        XCTAssertEqual(ModelCatalog.modelID(for: "mlx-community/gemma-4-e4b-4bit"), "gemma-4-e4b-4bit")
        XCTAssertEqual(ModelCatalog.modelID(for: "google/gemma-4"), "gemma-4")
    }

    func testAllItemsHaveValidURLs() {
        for item in ModelCatalog.all {
            XCTAssertNotNil(item.repoURL)
            XCTAssertNotNil(item.collectionURL)
        }
    }
}

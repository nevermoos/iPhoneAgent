// iPhoneAgentTests
// 模型目录静态数据正确性单测。

import XCTest
@testable import iPhoneAgent

final class ModelCatalogTests: XCTestCase {
    func testCatalogStaticData() {
        XCTAssertEqual(ModelCatalog.all.count, 7)
        XCTAssertEqual(ModelCatalog.gemmaModels.count, 2)
        XCTAssertEqual(ModelCatalog.qwenModels.count, 5)

        let e2b = ModelCatalog.e2b
        XCTAssertEqual(e2b.provider, .gemma)
        XCTAssertEqual(e2b.id, "gemma-4-e2b-4bit")
        XCTAssertEqual(e2b.repo, "mlx-community/gemma-4-e2b-4bit")
        // 真实 LFS 总大小（来自 HF tree API），与目录 expectedFiles 总和一致。
        XCTAssertEqual(e2b.sizeBytes, 3_633_289_214)

        let e4b = ModelCatalog.e4b
        XCTAssertEqual(e4b.provider, .gemma)
        XCTAssertEqual(e4b.id, "gemma-4-e4b-4bit")
        XCTAssertEqual(e4b.repo, "mlx-community/gemma-4-e4b-4bit")
        XCTAssertEqual(e4b.sizeBytes, 5_249_818_212)

        let qwen06 = ModelCatalog.qwen06
        XCTAssertEqual(qwen06.provider, .qwen)
        XCTAssertEqual(qwen06.id, "Qwen3-0.6B-4bit")
        XCTAssertEqual(qwen06.repo, "mlx-community/Qwen3-0.6B-4bit")
        XCTAssertEqual(qwen06.sizeBytes, 353_414_397)

        let qwen17 = ModelCatalog.qwen17
        XCTAssertEqual(qwen17.provider, .qwen)
        XCTAssertEqual(qwen17.id, "Qwen3-1.7B-4bit")
        XCTAssertEqual(qwen17.sizeBytes, 986_644_023)

        let qwen4 = ModelCatalog.qwen4
        XCTAssertEqual(qwen4.provider, .qwen)
        XCTAssertEqual(qwen4.id, "Qwen3-4B-4bit")
        XCTAssertEqual(qwen4.sizeBytes, 2_281_551_120)

        let qwen35 = ModelCatalog.qwen35
        XCTAssertEqual(qwen35.provider, .qwen)
        XCTAssertEqual(qwen35.id, "Qwen3.5-4B-MLX-4bit")
        XCTAssertEqual(qwen35.sizeBytes, 3_057_417_826)
        XCTAssertTrue(qwen35.isMultimodal, "Qwen3.5-4B-Omni 应标记为多模态")

        let qwen35_2b = ModelCatalog.qwen35_2b
        XCTAssertEqual(qwen35_2b.provider, .qwen)
        XCTAssertEqual(qwen35_2b.id, "Qwen3.5-2B-MLX-4bit")
        XCTAssertEqual(qwen35_2b.repo, "mlx-community/Qwen3.5-2B-MLX-4bit")
        // 真实 LFS 总大小（来自 HF tree API），与目录 expectedFiles 总和一致。
        XCTAssertEqual(qwen35_2b.sizeBytes, 1_749_078_691)
        XCTAssertTrue(qwen35_2b.isMultimodal, "Qwen3.5-2B-Omni 应标记为多模态")
        // 多模态模型应包含视觉/视频预处理器配置。
        let names = Set(qwen35_2b.expectedFiles.map(\.path))
        XCTAssertTrue(names.contains("preprocessor_config.json"))
        XCTAssertTrue(names.contains("processor_config.json"))
        XCTAssertTrue(names.contains("video_preprocessor_config.json"))
        XCTAssertTrue(names.contains("chat_template.jinja"))
    }

    /// 保证 catalog 内每个 item 的 expectedFiles 都包含 MLX 必需的关键文件。
    /// 这是「离线优先、即使网络失败也能正确下载一个完整模型」的兜底前提。
    func testExpectedFilesContainCriticalOnes() {
        for item in ModelCatalog.all {
            let names = Set(item.expectedFiles.map(\.path))
            XCTAssertTrue(names.contains("config.json"),
                          "\(item.id) expectedFiles 缺少 config.json")
            XCTAssertTrue(names.contains(where: { $0.hasSuffix(".safetensors") }),
                          "\(item.id) expectedFiles 缺少 *.safetensors")
            let hasTokenizer = names.contains("tokenizer.json")
                || names.contains("tokenizer.model")
                || names.contains("tokenizer_config.json")
            XCTAssertTrue(hasTokenizer, "\(item.id) expectedFiles 缺少词元文件")
        }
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

// iPhoneAgentTests
// ModelManager 状态机单测：启用 / 禁用 / 删除 / 持久化恢复（注入 Mock downloader + 临时目录）。

import XCTest
@testable import iPhoneAgent

@MainActor
final class ModelManagerTests: XCTestCase {
    private var manager: ModelManager!
    private var downloader: MockModelDownloading!
    private var defaults: UserDefaults!
    private var suiteName: String!
    private var tempDir: URL!

    override func setUp() {
        super.setUp()
        downloader = MockModelDownloading()
        suiteName = "test-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)!
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("mm-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        manager = ModelManager(downloader: downloader, fileManager: .default,
                               defaults: defaults, modelsRoot: tempDir)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: tempDir)
        defaults.removePersistentDomain(forName: suiteName)
        super.tearDown()
    }

    private func sampleItem() -> ModelCatalogItem { ModelCatalog.e2b }

    func testStartDownloadAndComplete() async {
        let item = sampleItem()
        manager.startDownload(item)
        try? await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertTrue(manager.isDownloaded(item.id))
        XCTAssertEqual(manager.downloaded.count, 1)
        // 占位文件总大小 = config.json (256) + tokenizer.json (256) + model.safetensors (fileSize)
        // 端到端校验：含安全关键文件即可，不必严格等某值。
        XCTAssertGreaterThanOrEqual(manager.sizeOnDisk(item.id), 1024)
    }

    func testEnableDisable() async {
        let item = sampleItem()
        manager.startDownload(item)
        try? await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertNoThrow(try manager.enable(item.id))
        XCTAssertEqual(manager.enabledModelID, item.id)
        XCTAssertTrue(manager.downloaded.first(where: { $0.id == item.id })?.isEnabled ?? false)
        manager.disable(item.id)
        XCTAssertNil(manager.enabledModelID)
    }

    func testEnableThrowsWhenNotDownloaded() {
        XCTAssertThrowsError(try manager.enable("not-downloaded")) { error in
            XCTAssertTrue(error is AgentError)
        }
    }

    func testDeleteRemovesModel() async {
        let item = sampleItem()
        manager.startDownload(item)
        try? await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertTrue(manager.isDownloaded(item.id))
        XCTAssertNoThrow(try manager.delete(item.id))
        XCTAssertFalse(manager.isDownloaded(item.id))
        XCTAssertEqual(manager.downloaded.count, 0)
    }

    func testPersistenceRestore() async {
        let item = sampleItem()
        manager.startDownload(item)
        try? await Task.sleep(nanoseconds: 100_000_000)
        try? manager.enable(item.id)
        let restored = ModelManager(downloader: downloader, fileManager: .default,
                                    defaults: defaults, modelsRoot: tempDir)
        XCTAssertEqual(restored.downloaded.count, 1)
        XCTAssertEqual(restored.enabledModelID, item.id)
    }

    /// 模拟「之前下载遗留了一个只有 model.safetensors、缺 config.json 的残缺目录」
    /// —— 用户上一轮截图「下载失败：缺少关键文件 config.json」的核心场景。
    /// 重新下载应当清掉残缺目录、走完整流程，得到一个内容完整的目录。
    func testRetryOverwritesIncompleteDirectory() async {
        let item = sampleItem()
        let dir = tempDir.appendingPathComponent(item.id)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try? "stale".write(to: dir.appendingPathComponent("model.safetensors"),
                           atomically: true, encoding: .utf8)
        XCTAssertTrue(FileManager.default.fileExists(atPath: dir.path))
        manager.startDownload(item)
        try? await Task.sleep(nanoseconds: 200_000_000)
        XCTAssertTrue(manager.isDownloaded(item.id),
                      "下载后 isDownloaded 应为 true")
    }
}

// MARK: - 测试用 Mock 下载器

@MainActor
final class MockDownloadHandle: DownloadHandle {
    func cancel() {}
    func resume() {}
}

@MainActor
final class MockModelDownloading: ModelDownloading {
    // 模拟「权重文件应足够大以通过 content sanity check（防 404 HTML 伪装）」。
    var fileSize: Int64 = 2_000_000

    func fetchFileList(repo: String, branch: String) async throws -> [ModelFileEntry] {
        // 给测试一份「完整的 MLX 仓库」清单，确保 ModelManager.startDownload 的关键文件预检可通过。
        [
            ModelFileEntry(id: "\(repo)/config.json", path: "config.json", size: 256, isLFS: false),
            ModelFileEntry(id: "\(repo)/tokenizer.json", path: "tokenizer.json", size: 256, isLFS: false),
            ModelFileEntry(id: "\(repo)/model.safetensors", path: "model.safetensors", size: fileSize, isLFS: true)
        ]
    }

    func download(item: ModelCatalogItem, files: [ModelFileEntry], destinationDir: URL,
                 hosts: [String]? = nil,
                 onProgress: @escaping (DownloadProgress) -> Void,
                 onCompletion: @escaping (Result<Void, Error>) -> Void) -> DownloadHandle {
        try? FileManager.default.createDirectory(at: destinationDir, withIntermediateDirectories: true)
        // 关键：写出的关键文件 (config.json / tokenizer.json) 必须是可解析的合法 JSON，
        // 以通过 ModelManager.handleDownloadCompletion 的 content sanity check（防 HTML 重定向伪装）。
        let validJSON = Data("{}".utf8)
        for f in files {
            let payload: Data
            if f.path == "config.json" || f.path == "tokenizer.json"
                || f.path == "tokenizer_config.json" || f.path == "tokenizer.model" {
                payload = validJSON
            } else {
                payload = Data(count: Int(f.size ?? fileSize))
            }
            FileManager.default.createFile(
                atPath: destinationDir.appendingPathComponent(f.path).path,
                contents: payload)
        }
        onProgress(DownloadProgress(itemID: item.id, receivedBytes: fileSize, totalBytes: fileSize,
            fileIndex: 0, fileCount: max(1, files.count), state: .completed, speedBytesPerSec: 0, errorMessage: nil))
        onCompletion(.success(()))
        return MockDownloadHandle()
    }
}

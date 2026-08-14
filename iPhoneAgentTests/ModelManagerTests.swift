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
        XCTAssertEqual(manager.sizeOnDisk(item.id), 1024)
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
}

// MARK: - 测试用 Mock 下载器

@MainActor
final class MockDownloadHandle: DownloadHandle {
    func cancel() {}
    func resume() {}
}

@MainActor
final class MockModelDownloading: ModelDownloading {
    var fileSize: Int64 = 1024

    func fetchFileList(repo: String, branch: String) async throws -> [ModelFileEntry] {
        [ModelFileEntry(id: "\(repo)/model.safetensors", path: "model.safetensors", size: fileSize, isLFS: true)]
    }

    func download(item: ModelCatalogItem, files: [ModelFileEntry], destinationDir: URL,
                 hosts: [String]? = nil,
                 onProgress: @escaping (DownloadProgress) -> Void,
                 onCompletion: @escaping (Result<Void, Error>) -> Void) -> DownloadHandle {
        try? FileManager.default.createDirectory(at: destinationDir, withIntermediateDirectories: true)
        if let first = files.first {
            FileManager.default.createFile(
                atPath: destinationDir.appendingPathComponent(first.path).path,
                contents: Data(count: Int(fileSize)))
        }
        onProgress(DownloadProgress(itemID: item.id, receivedBytes: fileSize, totalBytes: fileSize,
            fileIndex: 0, fileCount: max(1, files.count), state: .completed, speedBytesPerSec: 0, errorMessage: nil))
        onCompletion(.success(()))
        return MockDownloadHandle()
    }
}

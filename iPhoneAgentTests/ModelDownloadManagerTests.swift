// iPhoneAgentTests
// 下载管理器单测：MockURLSession 覆盖 成功 / 取消 / 失败重试 / 多分片聚合。

import XCTest
@testable import iPhoneAgent

@MainActor
final class ModelDownloadManagerTests: XCTestCase {
    private var manager: URLSessionModelDownloadManager!
    private var session: MockURLSession!

    override func setUp() {
        super.setUp()
        session = MockURLSession()
        manager = URLSessionModelDownloadManager(session: session)
    }

    private func makeItem() -> ModelCatalogItem {
        ModelCatalog.e2b
    }

    private func makeFile(_ name: String, size: Int64) -> ModelFileEntry {
        ModelFileEntry(id: "mlx-community/gemma-4-e2b-4bit/\(name)", path: name, size: size, isLFS: true)
    }

    func testDownloadSuccess() {
        session.simulateTotalBytes = 100
        let item = makeItem()
        let file = makeFile("model.safetensors", size: 100)
        let exp = expectation(description: "completed")
        var result: Result<Void, Error>?
        var last: DownloadProgress?
        _ = manager.download(item: item, files: [file],
            destinationDir: FileManager.default.temporaryDirectory.appendingPathComponent("dl-success"),
            onProgress: { last = $0 },
            onCompletion: { r in result = r; exp.fulfill() })
        session.createdTasks.first?.simulate()
        wait(for: [exp], timeout: 2)
        if case .success = result! { } else { XCTFail("应成功，实际 \(String(describing: result))") }
        XCTAssertEqual(last?.state, .completed)
    }

    func testDownloadCancel() {
        let item = makeItem()
        let file = makeFile("model.safetensors", size: 100)
        let exp = expectation(description: "cancelled")
        var result: Result<Void, Error>?
        let handle = manager.download(item: item, files: [file],
            destinationDir: FileManager.default.temporaryDirectory.appendingPathComponent("dl-cancel"),
            onProgress: { _ in },
            onCompletion: { r in result = r; exp.fulfill() })
        handle.cancel()
        wait(for: [exp], timeout: 2)
        if case .failure(let e) = result! {
            let ns = e as NSError
            XCTAssertEqual(ns.domain, NSURLErrorDomain)
            XCTAssertEqual(ns.code, NSURLErrorCancelled)
        } else {
            XCTFail("应失败（取消）")
        }
    }

    func testDownloadFailureThenRetrySuccess() {
        session.simulateError = NSError(domain: "mock", code: 42)
        let item = makeItem()
        let file = makeFile("model.safetensors", size: 100)
        let exp1 = expectation(description: "fail")
        var result1: Result<Void, Error>?
        _ = manager.download(item: item, files: [file],
            destinationDir: FileManager.default.temporaryDirectory.appendingPathComponent("dl-retry"),
            onProgress: { _ in },
            onCompletion: { r in result1 = r; exp1.fulfill() })
        session.createdTasks.first?.simulate()
        wait(for: [exp1], timeout: 2)
        if case .success = result1! { XCTFail("第一次应失败") }

        session.simulateError = nil
        session.simulateTotalBytes = 100
        let exp2 = expectation(description: "retry-success")
        var result2: Result<Void, Error>?
        _ = manager.download(item: item, files: [file],
            destinationDir: FileManager.default.temporaryDirectory.appendingPathComponent("dl-retry"),
            onProgress: { _ in },
            onCompletion: { r in result2 = r; exp2.fulfill() })
        session.createdTasks.last?.simulate()
        wait(for: [exp2], timeout: 2)
        if case .success = result2! { } else { XCTFail("重试应成功") }
    }

    func testMultiFileAggregation() async {
        session.simulateTotalBytes = 100
        let item = makeItem()
        let f1 = makeFile("a.safetensors", size: 100)
        let f2 = makeFile("b.safetensors", size: 100)
        let exp = expectation(description: "multi")
        var last: DownloadProgress?
        var result: Result<Void, Error>?
        _ = manager.download(item: item, files: [f1, f2],
            destinationDir: FileManager.default.temporaryDirectory.appendingPathComponent("dl-multi"),
            onProgress: { last = $0 },
            onCompletion: { r in result = r; exp.fulfill() })
        // 确定性驱动：循环模拟所有已创建（未模拟）的任务，直到完成。
        var driven = 0
        for _ in 0..<10 {
            while driven < session.createdTasks.count {
                session.createdTasks[driven].simulate()
                driven += 1
            }
            try? await Task.yield()
            if result != nil { break }
        }
        wait(for: [exp], timeout: 2)
        if case .success = result! { } else { XCTFail("多分片应成功") }
        XCTAssertEqual(last?.totalBytes, 200)
        XCTAssertEqual(last?.receivedBytes, 200)
        XCTAssertEqual(last?.fileCount, 2)
    }
}

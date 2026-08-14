// iPhoneAgentTests
// 下载管理器单测：MockURLSession 覆盖 成功 / 取消 / 失败重试 / 多分片聚合。

import XCTest
@testable import iPhoneAgent

// MARK: - 按 host 失败的 Mock（生产 MockURLSession 定义在 ModelDownloadManager.swift 中，
// 按约束不修改生产文件，故在此提供等价 Mock 并增加 failingHosts 能力，复用生产 MockDownloadTask）

/// 测试用网络会话：在 MockURLSession 行为基础上，新增「按 host 命中即抛 NSURLErrorDomain 网络错误」能力，
/// 用于确定性驱动 fetchFileList / download 的 host 兜底重试逻辑。
final class FailingHostsMockSession: URLSessionProtocol {
    var nextData: Data?
    var nextError: Error?
    var simulateTotalBytes: Int64 = 0
    var simulateError: Error?
    /// 命中的 host（url.host）将直接抛出 NSURLErrorDomain 网络错误，模拟该镜像不可达 / 被墙。
    var failingHosts: Set<String> = []
    private(set) var createdTasks: [MockDownloadTask] = []
    private var nextIdentifier: Int = 1

    var isMock: Bool { true }
    func data(from url: URL, timeout: TimeInterval) async throws -> (Data, URLResponse) {
        try await data(from: url)
    }

    func data(from url: URL) async throws -> (Data, URLResponse) {
        if failingHosts.contains(url.host ?? "") {
            throw NSError(domain: NSURLErrorDomain, code: NSURLErrorCannotConnectToHost, userInfo: nil)
        }
        if let e = nextError { throw e }
        let data = nextData ?? Data()
        let response = URLResponse(url: url, mimeType: "application/json",
                                   expectedContentLength: data.count, textEncodingName: nil)
        return (data, response)
    }

    func makeDownloadTask(url: URL, observer: DownloadProgressObserver) -> DownloadTaskProtocol {
        let t = MockDownloadTask(identifier: nextIdentifier, url: url, observer: observer)
        nextIdentifier += 1
        if simulateTotalBytes > 0 { t.simulateTotalBytes = simulateTotalBytes }
        if let e = simulateError { t.simulateError = e }
        createdTasks.append(t)
        return t
    }
}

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

    // MARK: - host 兜底重试

    /// 主镜像（hf-mirror.com）不可达时，fetchFileList 应回退到 huggingface.co 成功返回清单。
    @MainActor func testFetchFileListFallsBackToMirrorWhenPrimaryBlocked() async throws {
        let session = FailingHostsMockSession()
        // 模拟国内墙了镜像（此处纯测兜底逻辑）：主 host 命中 failingHosts 抛网络错误。
        session.failingHosts = ["hf-mirror.com"]
        // 备用 host（huggingface.co）成功返回一段合法 HF tree JSON。
        let json = "[{\"path\":\"model.safetensors\",\"type\":\"file\",\"size\":1024,\"lfs\":{\"size\":1024}}]"
        session.nextData = json.data(using: .utf8)!
        let manager = URLSessionModelDownloadManager(session: session)

        let files = try await manager.fetchFileList(repo: "mlx-community/gemma-4-e4b-4bit", branch: "main")

        XCTAssertEqual(files.count, 1)
        XCTAssertEqual(files.first?.path, "model.safetensors")
        XCTAssertEqual(files.first?.size, Int64(1024))
    }

    /// 所有 host 均不可达时，fetchFileList 应向上抛出错误而非返回空结果。
    @MainActor func testFetchFileListThrowsWhenAllHostsBlocked() async throws {
        let session = FailingHostsMockSession()
        session.failingHosts = ["hf-mirror.com", "huggingface.co"]
        session.nextData = nil
        let manager = URLSessionModelDownloadManager(session: session)

        var threw = false
        do {
            _ = try await manager.fetchFileList(repo: "mlx-community/gemma-4-e4b-4bit", branch: "main")
        } catch {
            threw = true
        }
        XCTAssertTrue(threw, "所有 host 不可达时应抛出错误")
    }

    /// 真实文件下载在某 host 发生网络错误（NSURLErrorDomain，非取消）时，应自动切到下一个 host 重下同一文件并最终成功。
    func testDownloadRetriesNextHostOnNetworkError() async {
        // 构造含两个不同 host 的 manager；第一个 host 模拟网络层错误，第二个 host 成功。
        let hosts = ["https://hf-mirror.com", "https://huggingface.co"]
        let retrySession = MockURLSession()
        retrySession.simulateError = NSError(domain: NSURLErrorDomain, code: NSURLErrorCannotConnectToHost, userInfo: nil)
        retrySession.simulateTotalBytes = 100
        let retryManager = URLSessionModelDownloadManager(session: retrySession, hosts: hosts)
        let item = makeItem()
        let file = makeFile("model.safetensors", size: 100)
        let exp = expectation(description: "retry-host")
        var result: Result<Void, Error>?
        _ = retryManager.download(item: item, files: [file],
            destinationDir: FileManager.default.temporaryDirectory.appendingPathComponent("dl-host-retry"),
            onProgress: { _ in },
            onCompletion: { r in result = r; exp.fulfill() })

        // task1 已创建并捕获了 simulateError（网络错误）；在驱动前清空，使 task2 创建时无错误。
        let task1 = retrySession.createdTasks.first!
        retrySession.simulateError = nil
        task1.simulate()

        // 确定性驱动：等待 retry 在 MainActor 上创建 task2 并模拟其成功。
        var driven = 1
        for _ in 0..<10 {
            while driven < retrySession.createdTasks.count {
                retrySession.createdTasks[driven].simulate()
                driven += 1
            }
            try? await Task.yield()
            if result != nil { break }
        }
        wait(for: [exp], timeout: 2)

        let task2 = retrySession.createdTasks.dropFirst().first!
        XCTAssertNotEqual(task1.url.host, task2.url.host, "兜底应切换到不同的 host")
        if case .success = result! { } else { XCTFail("切到备用 host 后应成功，实际 \(String(describing: result))") }
    }
}

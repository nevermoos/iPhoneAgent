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

/// 镜像返回 HTML 重定向页（mimeType=text/html），用于验证 parseTree 的 mime 校验。
final class HTMLRedirectMockSession: URLSessionProtocol {
    var isMock: Bool { true }
    private(set) var createdTasks: [MockDownloadTask] = []
    func data(from url: URL, timeout: TimeInterval) async throws -> (Data, URLResponse) {
        try await data(from: url)
    }
    func data(from url: URL) async throws -> (Data, URLResponse) {
        let html = "<html><body>redirecting…</body></html>".data(using: .utf8)!
        let response = URLResponse(url: url, mimeType: "text/html",
                                   expectedContentLength: html.count, textEncodingName: nil)
        return (html, response)
    }
    func makeDownloadTask(url: URL, observer: DownloadProgressObserver) -> DownloadTaskProtocol {
        let t = MockDownloadTask(identifier: createdTasks.count + 1, url: url, observer: observer)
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
        // 备用 host（huggingface.co）成功返回一段「完整 MLX 仓库」的 HF tree JSON：
        // 必须含 config.json / tokenizer.json / *.safetensors，否则会被完整性预检拒收。
        let json = """
        [
          {"path":"config.json","type":"file","size":937},
          {"path":"tokenizer.json","type":"file","size":11422654,"lfs":{"size":11422654}},
          {"path":"model.safetensors","type":"file","size":335450584,"lfs":{"size":335450584}}
        ]
        """
        session.nextData = json.data(using: .utf8)!
        let manager = URLSessionModelDownloadManager(session: session)

        let files = try await manager.fetchFileList(repo: "mlx-community/Qwen3-0.6B-4bit", branch: "main")

        XCTAssertGreaterThanOrEqual(files.count, 3)
        XCTAssertTrue(files.contains(where: { $0.path == "config.json" }))
        XCTAssertTrue(files.contains(where: { $0.path == "tokenizer.json" }))
        XCTAssertTrue(files.contains(where: { $0.path == "model.safetensors" }))
    }

    /// 即便备用 host 可达，但返回的清单缺少关键文件时，fetchFileList 应抛错让上层走静态兜底。
    @MainActor func testFetchFileListThrowsWhenListIncomplete() async throws {
        let session = FailingHostsMockSession()
        // 没有 failingHosts（均可达），但 nextData 给的是不完整清单。
        let json = """
        [{"path":"model.safetensors","type":"file","size":1024,"lfs":{"size":1024}}]
        """
        session.nextData = json.data(using: .utf8)!
        let manager = URLSessionModelDownloadManager(session: session)

        var threw = false
        do {
            _ = try await manager.fetchFileList(repo: "mlx-community/Qwen3-0.6B-4bit", branch: "main")
        } catch {
            threw = true
        }
        XCTAssertTrue(threw, "清单缺少 config.json/tokenizer.json 时应抛出错误让上层兜底")
    }

    /// 即便备用 host 可达，但返回的是 HTML 重定向页（mimeType 非 json）时，应抛出明确错误。
    @MainActor func testFetchFileListThrowsWhenNonJSON() async throws {
        let session = HTMLRedirectMockSession()
        let manager = URLSessionModelDownloadManager(session: session)

        var threw = false
        do {
            _ = try await manager.fetchFileList(repo: "mlx-community/Qwen3-0.6B-4bit", branch: "main")
        } catch {
            threw = true
        }
        XCTAssertTrue(threw, "返回 HTML 重定向时应抛错（避免静默 fallback）")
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

    // MARK: - atomic staging

    /// 第一个文件失败时，destinationDir 必须**绝对不可见**任何残缺文件——
    /// 必须只存在 staging 目录，atomic 提交没发生。
    func testAtomicStagingDoesNotPolluteDestinationOnFailure() throws {
        let fm = FileManager.default
        let safeName = "dl-atomic-\(UUID().uuidString.prefix(8))"
        let dest = FileManager.default.temporaryDirectory.appendingPathComponent(safeName)
        // 清空父目录中可能残留的同名 staging
        let parent = dest.deletingLastPathComponent()
        if let names = try? fm.contentsOfDirectory(atPath: parent.path) {
            for name in names where name.contains(safeName) {
                try? fm.removeItem(at: parent.appendingPathComponent(name))
            }
        }

        session.simulateError = NSError(domain: "mock", code: 42)
        let item = makeItem()
        let file = makeFile("config.json", size: 100)
        let exp = expectation(description: "fail")
        var result: Result<Void, Error>?
        _ = manager.download(item: item, files: [file],
            destinationDir: dest,
            onProgress: { _ in },
            onCompletion: { r in result = r; exp.fulfill() })
        session.createdTasks.first?.simulate()
        wait(for: [exp], timeout: 2)
        if case .success = result! { XCTFail("模拟错误时应失败") }
        // destination 不应存在（整批全部清理）
        XCTAssertFalse(fm.fileExists(atPath: dest.path),
                       "下载失败时不应让残缺目录出现在 destination 位置")
        // staging 目录也不应残留
        if let names = try? fm.contentsOfDirectory(atPath: parent.path) {
            for name in names where name.contains(safeName) {
                XCTAssertFalse(name.contains("staging-"),
                               "staging 目录应在 abort 时被清理：\(name)")
            }
        }
    }

    /// 全部文件成功时，destination 应被 staging atomic promote 出来，staging 不应残留。
    func testAtomicStagingPromotesOnSuccess() throws {
        let fm = FileManager.default
        let safeName = "dl-promote-\(UUID().uuidString.prefix(8))"
        let dest = FileManager.default.temporaryDirectory.appendingPathComponent(safeName)
        let parent = dest.deletingLastPathComponent()
        if let names = try? fm.contentsOfDirectory(atPath: parent.path) {
            for name in names where name.contains(safeName) {
                try? fm.removeItem(at: parent.appendingPathComponent(name))
            }
        }

        session.simulateTotalBytes = 100
        let item = makeItem()
        // 单文件：成功路径
        let file = makeFile("model.safetensors", size: 100)
        let exp = expectation(description: "completed")
        var result: Result<Void, Error>?
        _ = manager.download(item: item, files: [file],
            destinationDir: dest,
            onProgress: { _ in },
            onCompletion: { r in result = r; exp.fulfill() })
        session.createdTasks.first?.simulate()
        wait(for: [exp], timeout: 2)
        if case .success = result! { } else { XCTFail("应成功") }
        XCTAssertTrue(fm.fileExists(atPath: dest.path), "成功后 destination 应存在")
        // staging 不应残留
        if let names = try? fm.contentsOfDirectory(atPath: parent.path) {
            for name in names where name.contains(safeName) {
                XCTAssertFalse(name.contains("staging-"),
                               "成功后不应残留 staging 目录：\(name)")
            }
        }
        // destination 中文件应可见
        XCTAssertTrue(fm.fileExists(atPath: dest.appendingPathComponent("model.safetensors").path))
    }

    /// 开始下载前已存在的 destination 目录应被备份为 .bak-<n>，成功 promote 后被清掉。
    func testAtomicStagingBacksUpPreviousDestination() throws {
        let fm = FileManager.default
        let safeName = "dl-backup-\(UUID().uuidString.prefix(8))"
        let dest = FileManager.default.temporaryDirectory.appendingPathComponent(safeName)
        let parent = dest.deletingLastPathComponent()
        if let names = try? fm.contentsOfDirectory(atPath: parent.path) {
            for name in names where name.contains(safeName) {
                try? fm.removeItem(at: parent.appendingPathComponent(name))
            }
        }
        // 预先写一个旧文件到 destination
        try fm.createDirectory(at: dest, withIntermediateDirectories: true)
        try "old".write(to: dest.appendingPathComponent("stale.txt"), atomically: true, encoding: .utf8)

        session.simulateTotalBytes = 100
        let item = makeItem()
        let file = makeFile("model.safetensors", size: 100)
        let exp = expectation(description: "completed")
        var result: Result<Void, Error>?
        _ = manager.download(item: item, files: [file], destinationDir: dest,
            onProgress: { _ in },
            onCompletion: { r in result = r; exp.fulfill() })
        session.createdTasks.first?.simulate()
        wait(for: [exp], timeout: 2)
        if case .success = result! { } else { XCTFail("应成功") }
        // 成功后 destination 应该只有新文件，不应再有 stale.txt
        let staleExists = fm.fileExists(atPath: dest.appendingPathComponent("stale.txt").path)
        XCTAssertFalse(staleExists, "应 atomic 覆盖旧目录而非并存")
        XCTAssertTrue(fm.fileExists(atPath: dest.appendingPathComponent("model.safetensors").path))
        // backup 应被清掉
        if let names = try? fm.contentsOfDirectory(atPath: parent.path) {
            for name in names where name.hasPrefix("\(safeName).bak-") {
                XCTFail("成功后不应残留 backup：\(name)")
            }
        }
    }
}

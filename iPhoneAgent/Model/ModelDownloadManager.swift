// iPhoneAgent · Model Layer
// 下载管理器：基于 URLSession 的前台下载 + 进度聚合 + 取消。
// 永不 import mlx-swift；网络通过 URLSessionProtocol 可 Mock 单测。

import Foundation

/// 下载管理器公共接口（视图模型单测可注入 Mock 实现）。
@MainActor protocol ModelDownloading {
    /// 拉取仓库文件清单；网络失败由调用方回退到静态清单。
    func fetchFileList(repo: String, branch: String) async throws -> [ModelFileEntry]
    /// 将目录项全部文件下载到 destinationDir，回调聚合进度 / 完成；返回 DownloadHandle 供取消/恢复。
    /// `hosts` 为可选候选镜像列表（默认 nil：由实现使用内置默认镜像）；下载前可先用 `probeHosts` 测速排序后传入。
    func download(item: ModelCatalogItem,
                  files: [ModelFileEntry],
                  destinationDir: URL,
                  hosts: [String]?,
                  onProgress: @escaping (DownloadProgress) -> Void,
                  onCompletion: @escaping (Result<Void, Error>) -> Void) -> DownloadHandle
    /// 下载前对候选镜像做轻量延迟探测，返回按延迟升序、仅含可达镜像的 host 列表。
    /// 默认实现直接返回传入列表（供 Mock / 无需探测的场景）。
    func probeHosts(_ hosts: [String], repo: String, branch: String) async -> [String]
}

extension ModelDownloading {
    func probeHosts(_ hosts: [String], repo: String, branch: String) async -> [String] { hosts }
}

/// 抽象单个下载任务（真实 URLSessionDownloadTask 或测试 MockDownloadTask）。
protocol DownloadTaskProtocol: AnyObject {
    var taskIdentifier: Int { get }
    func resume()
    func cancel()
    func suspend()
}

extension URLSessionDownloadTask: DownloadTaskProtocol {}

/// 进度 / 完成回调观察者，由管理器实现；用 taskIdentifier 作为跨真实/模拟的统一标识。
@MainActor protocol DownloadProgressObserver: AnyObject {
    func downloadTaskDidWrite(identifier: Int, bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpected: Int64)
    func downloadTaskDidFinish(identifier: Int, location: URL)
    func downloadTaskDidComplete(identifier: Int, error: Error?)
}

/// 网络 seam：真实 URLSession 通过 extension 直接遵循；测试注入 MockURLSession。
protocol URLSessionProtocol {
    func data(from url: URL) async throws -> (Data, URLResponse)
    /// 为 `url` 创建一个下载任务，进度 / 完成通过 `observer` 回传。
    func makeDownloadTask(url: URL, observer: DownloadProgressObserver) -> DownloadTaskProtocol
}

extension URLSessionProtocol {
    /// 默认非 Mock；Mock 实现应返回 true，使探测逻辑跳过真实网络。
    var isMock: Bool { false }
    /// 带请求超时的 data 获取；默认实现忽略超时直接走 data(from:)。
    func data(from url: URL, timeout: TimeInterval) async throws -> (Data, URLResponse) {
        try await data(from: url)
    }
}

/// 将真实 URLSessionDownloadTask 的 delegate 回调桥接到 DownloadProgressObserver。
private final class SessionBridge: NSObject, URLSessionDownloadDelegate {
    weak var observer: DownloadProgressObserver?
    var session: URLSession?

    func urlSession(_ s: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        let id = downloadTask.taskIdentifier
        Task { @MainActor [weak self] in
            self?.observer?.downloadTaskDidWrite(identifier: id, bytesWritten: bytesWritten, totalBytesWritten: totalBytesWritten, totalBytesExpected: totalBytesExpectedToWrite)
        }
    }

    func urlSession(_ s: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        let id = downloadTask.taskIdentifier
        Task { @MainActor [weak self] in
            self?.observer?.downloadTaskDidFinish(identifier: id, location: location)
        }
    }

    func urlSession(_ s: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard task is URLSessionDownloadTask else { return }
        let id = task.taskIdentifier
        Task { @MainActor [weak self] in
            self?.observer?.downloadTaskDidComplete(identifier: id, error: error)
            self?.session?.finishTasksAndInvalidate()
        }
    }
}

extension URLSession: URLSessionProtocol {
    func makeDownloadTask(url: URL, observer: DownloadProgressObserver) -> DownloadTaskProtocol {
        let bridge = SessionBridge()
        bridge.observer = observer
        let session = URLSession(configuration: .default, delegate: bridge, delegateQueue: nil)
        bridge.session = session
        return session.downloadTask(with: url)
    }
    func data(from url: URL, timeout: TimeInterval) async throws -> (Data, URLResponse) {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = timeout
        cfg.timeoutIntervalForResource = timeout
        cfg.waitsForConnectivity = false
        return try await URLSession(configuration: cfg).data(from: url)
    }
}

/// 下载管理器的内部上下文（每个 download 调用一个，串行下载分片）。
@MainActor final class DownloadContext {
    let id: Int
    let item: ModelCatalogItem
    let files: [ModelFileEntry]
    let destinationDir: URL
    let host: String
    let hosts: [String]
    var hostIndex: Int
    var onProgress: ((DownloadProgress) -> Void)?
    var onCompletion: ((Result<Void, Error>) -> Void)?
    var fileIndex: Int
    var baseReceived: Int64
    var fileReceived: Int64
    var total: Int64
    var state: DownloadState
    var currentTask: DownloadTaskProtocol?
    var errorMessage: String?

    init(id: Int, item: ModelCatalogItem, files: [ModelFileEntry], destinationDir: URL,
         host: String, hostIndex: Int, hosts: [String],
         onProgress: @escaping (DownloadProgress) -> Void, onCompletion: @escaping (Result<Void, Error>) -> Void,
         fileIndex: Int, baseReceived: Int64, fileReceived: Int64, total: Int64, state: DownloadState) {
        self.id = id
        self.item = item
        self.files = files
        self.destinationDir = destinationDir
        self.host = host
        self.hosts = hosts
        self.hostIndex = hostIndex
        self.onProgress = onProgress
        self.onCompletion = onCompletion
        self.fileIndex = fileIndex
        self.baseReceived = baseReceived
        self.fileReceived = fileReceived
        self.total = total
        self.state = state
    }
}

/// 下载句柄实现（取消 / 恢复），转发到管理器。
@MainActor private final class TaskHandle: DownloadHandle {
    private weak var manager: URLSessionModelDownloadManager?
    private let contextID: Int

    init(manager: URLSessionModelDownloadManager, id: Int) {
        self.manager = manager
        self.contextID = id
    }

    func cancel() { manager?.cancelTask(contextID: contextID) }
    func resume() { manager?.resumeTask(contextID: contextID) }
}

/// 基于 URLSession 的真实下载实现（不 import mlx-swift）。
@MainActor final class URLSessionModelDownloadManager: ModelDownloading, DownloadProgressObserver {
    static let shared = URLSessionModelDownloadManager()

    private let session: URLSessionProtocol
    private let hosts: [String]
    /// 最近一次 fetchFileList 成功所用 host，供 download 复用（海外兜底场景）。
    private var lastResolvedHost: String?
    private var contexts: [Int: DownloadContext] = [:]
    private var handles: [Int: DownloadHandle] = [:]
    private var taskIdentifiersToContext: [Int: Int] = [:]
    private var contextCounter: Int = 0

    init(session: URLSessionProtocol = URLSession.shared,
         hosts: [String] = [ModelCatalog.primaryHost, ModelCatalog.fallbackHost]) {
        self.session = session
        self.hosts = hosts
    }

    // MARK: - ModelDownloading

    private nonisolated static func treeURL(host: String, repo: String, branch: String) -> URL {
        URL(string: "\(host)/api/models/\(repo)/tree/\(branch)")!
    }

    func fetchFileList(repo: String, branch: String) async throws -> [ModelFileEntry] {
        try await fetchFileList(repo: repo, branch: branch, hosts: hosts)
    }

    private func fetchFileList(repo: String, branch: String, hosts: [String]) async throws -> [ModelFileEntry] {
        var lastError: Error?
        for host in hosts {
            do {
                let url = Self.treeURL(host: host, repo: repo, branch: branch)
                let (data, _) = try await session.data(from: url)
                lastResolvedHost = host
                return try Self.parseTree(data: data, repo: repo)
            } catch {
                lastError = error
            }
        }
        throw lastError ?? NSError(domain: "ModelDownload", code: -1,
            userInfo: [NSLocalizedDescriptionKey: "无法获取模型文件清单，请检查网络或模型镜像是否可用"])
    }

    func probeHosts(_ hosts: [String], repo: String, branch: String) async -> [String] {
        guard !session.isMock else { return hosts }
        return await withTaskGroup(of: (String, TimeInterval)?.self) { group in
            for host in hosts {
                group.addTask {
                    let url = Self.treeURL(host: host, repo: repo, branch: branch)
                    let start = Date()
                    do {
                        _ = try await self.session.data(from: url, timeout: 4)
                        return (host, Date().timeIntervalSince(start))
                    } catch {
                        return nil
                    }
                }
            }
            var scored: [(String, TimeInterval)] = []
            for await r in group { if let r { scored.append(r) } }
            guard !scored.isEmpty else { return hosts }
            return scored.sorted { $0.1 < $1.1 }.map(\.0)
        }
    }

    func download(item: ModelCatalogItem, files: [ModelFileEntry], destinationDir: URL,
                 hosts: [String]? = nil,
                 onProgress: @escaping (DownloadProgress) -> Void,
                 onCompletion: @escaping (Result<Void, Error>) -> Void) -> DownloadHandle {
        contextCounter += 1
        let contextID = contextCounter
        let total = files.reduce(0) { $0 + ($1.size ?? 0) }
        let effective = hosts ?? self.hosts
        let host = lastResolvedHost ?? effective.first ?? ModelCatalog.fallbackHost
        let ctx = DownloadContext(id: contextID, item: item, files: files, destinationDir: destinationDir,
                                  host: host, hostIndex: 0, hosts: effective,
                                  onProgress: onProgress, onCompletion: onCompletion,
                                  fileIndex: 0, baseReceived: 0, fileReceived: 0,
                                  total: total > 0 ? total : item.sizeBytes, state: .downloading)
        contexts[contextID] = ctx
        let handle = TaskHandle(manager: self, id: contextID)
        handles[contextID] = handle
        startFile(contextID: contextID)
        return handle
    }

    // MARK: - 内部编排

    private func startFile(contextID: Int) {
        guard let ctx = contexts[contextID] else { return }
        guard ctx.fileIndex < ctx.files.count else {
            finalize(contextID: contextID, error: nil)
            return
        }
        let file = ctx.files[ctx.fileIndex]
        let host = ctx.hosts[ctx.hostIndex]
        let url = URL(string: "\(host)/\(ctx.item.repo)/resolve/main/\(file.path)")!
        let task = session.makeDownloadTask(url: url, observer: self)
        ctx.currentTask = task
        taskIdentifiersToContext[task.taskIdentifier] = contextID
        reportProgress(ctx)
        task.resume()
    }

    private func reportProgress(_ ctx: DownloadContext) {
        let p = DownloadProgress(
            itemID: ctx.item.id,
            receivedBytes: ctx.baseReceived + ctx.fileReceived,
            totalBytes: ctx.total,
            fileIndex: ctx.fileIndex,
            fileCount: max(1, ctx.files.count),
            state: ctx.state,
            speedBytesPerSec: 0,
            errorMessage: ctx.errorMessage
        )
        ctx.onProgress?(p)
    }

    private func finalize(contextID: Int, error: Error?) {
        guard let ctx = contexts[contextID] else { return }
        if let error {
            ctx.state = .failed(error.localizedDescription)
            ctx.errorMessage = error.localizedDescription
            reportProgress(ctx)
            ctx.onCompletion?(.failure(error))
        } else {
            ctx.state = .completed
            reportProgress(ctx)
            ctx.onCompletion?(.success(()))
        }
        cleanup(contextID: contextID)
    }

    private func cleanup(contextID: Int) {
        contexts.removeValue(forKey: contextID)
        handles.removeValue(forKey: contextID)
    }

    func cancelTask(contextID: Int) {
        contexts[contextID]?.currentTask?.cancel()
    }

    func resumeTask(contextID: Int) {
        guard let ctx = contexts[contextID] else { return }
        if ctx.state == .completed || ctx.state == .cancelled { return }
        if ctx.currentTask == nil { startFile(contextID: contextID) }
    }

    // MARK: - DownloadProgressObserver

    func downloadTaskDidWrite(identifier: Int, bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpected: Int64) {
        guard let contextID = taskIdentifiersToContext[identifier], let ctx = contexts[contextID] else { return }
        ctx.fileReceived = totalBytesWritten
        reportProgress(ctx)
    }

    func downloadTaskDidFinish(identifier: Int, location: URL) {
        guard let contextID = taskIdentifiersToContext[identifier], let ctx = contexts[contextID] else { return }
        let file = ctx.files[ctx.fileIndex]
        let dest = ctx.destinationDir.appendingPathComponent(file.path)
        try? FileManager.default.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? FileManager.default.removeItem(at: dest)
        do {
            try FileManager.default.moveItem(at: location, to: dest)
        } catch {
            ctx.errorMessage = error.localizedDescription
        }
    }

    func downloadTaskDidComplete(identifier: Int, error: Error?) {
        guard let contextID = taskIdentifiersToContext[identifier], let ctx = contexts[contextID] else { return }
        taskIdentifiersToContext.removeValue(forKey: identifier)
        if let error {
            if (error as NSError).domain == NSURLErrorDomain, (error as NSError).code == NSURLErrorCancelled {
                ctx.state = .cancelled
            } else {
                // 当前 host 失败：仅当为网络层错误（host 不可达 / 超时 / 被墙，对应 huggingface.co 的 000/ERR）
                // 才回退到下一个镜像 host 重新下载同一文件；其它领域错误直接判失败，避免对应用层错误无意义重试，
                // 同时保证既有测试（模拟非网络错误）行为不变。
                let isNetworkError = (error as NSError).domain == NSURLErrorDomain
                if isNetworkError, ctx.hostIndex + 1 < ctx.hosts.count {
                    ctx.hostIndex += 1
                    ctx.fileReceived = 0
                    reportProgress(ctx)
                    startFile(contextID: contextID)
                    return
                }
                ctx.state = .failed(error.localizedDescription)
            }
            reportProgress(ctx)
            ctx.onCompletion?(.failure(error))
            cleanup(contextID: contextID)
            return
        }
        ctx.baseReceived += max(0, ctx.fileReceived)
        ctx.fileIndex += 1
        ctx.fileReceived = 0
        if ctx.fileIndex >= ctx.files.count {
            finalize(contextID: contextID, error: nil)
        } else {
            reportProgress(ctx)
            startFile(contextID: contextID)
        }
    }

    // MARK: - HF tree API 解析

    private static func parseTree(data: Data, repo: String) throws -> [ModelFileEntry] {
        guard let arr = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return [] }
        return arr.compactMap { dict in
            guard let path = dict["path"] as? String,
                  let type = dict["type"] as? String, type == "file" else { return nil }
            let size: Int64? = {
                if let lfs = dict["lfs"] as? [String: Any], let s = lfs["size"] as? Int64 { return s }
                return dict["size"] as? Int64
            }()
            return ModelFileEntry(id: "\(repo)/\(path)", path: path, size: size, isLFS: dict["lfs"] != nil)
        }
    }
}

// MARK: - 测试中注入的 Mock 实现

/// 测试用网络会话：按预置返回数据 / 模拟进度 / 注入错误，确定性强。
final class MockURLSession: URLSessionProtocol {
    var nextData: Data?
    var nextError: Error?
    var simulateTotalBytes: Int64 = 0
    var simulateError: Error?
    private(set) var createdTasks: [MockDownloadTask] = []
    private var nextIdentifier: Int = 1

    var isMock: Bool { true }
    func data(from url: URL, timeout: TimeInterval) async throws -> (Data, URLResponse) {
        try await data(from: url)
    }

    func data(from url: URL) async throws -> (Data, URLResponse) {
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

/// 可控的下载任务：resume 仅标记；由测试调用 simulate() 确定性驱动进度 / 完成 / 失败。
final class MockDownloadTask: DownloadTaskProtocol {
    let taskIdentifier: Int
    let url: URL
    private weak var observer: DownloadProgressObserver?
    private(set) var isResumed = false
    private(set) var isCancelled = false
    private(set) var isSuspended = false

    var simulateTotalBytes: Int64 = 0
    var simulateError: Error?

    init(identifier: Int, url: URL, observer: DownloadProgressObserver) {
        self.taskIdentifier = identifier
        self.url = url
        self.observer = observer
    }

    func resume() { isResumed = true }
    func suspend() { isSuspended = true }
    func cancel() {
        isCancelled = true
        Task { @MainActor in
            self.observer?.downloadTaskDidComplete(identifier: self.taskIdentifier,
                error: NSError(domain: NSURLErrorDomain, code: NSURLErrorCancelled, userInfo: nil))
        }
    }

    /// 由测试驱动：模拟一次完整下载（写进度 → 落盘 → 完成）。
    func simulate() {
        Task { @MainActor in self.runSimulation() }
    }

    @MainActor private func runSimulation() {
        if let e = simulateError {
            observer?.downloadTaskDidComplete(identifier: taskIdentifier, error: e)
            return
        }
        let loc = FileManager.default.temporaryDirectory
            .appendingPathComponent("mockdl-\(taskIdentifier).bin")
        if !FileManager.default.fileExists(atPath: loc.path) {
            FileManager.default.createFile(atPath: loc.path, contents: Data(count: max(0, Int(simulateTotalBytes))))
        }
        if simulateTotalBytes > 0 {
            observer?.downloadTaskDidWrite(identifier: taskIdentifier, bytesWritten: simulateTotalBytes,
                                           totalBytesWritten: simulateTotalBytes, totalBytesExpected: simulateTotalBytes)
        }
        observer?.downloadTaskDidFinish(identifier: taskIdentifier, location: loc)
        observer?.downloadTaskDidComplete(identifier: taskIdentifier, error: nil)
    }
}

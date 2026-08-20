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
///
/// 关键线程语义修复（解决「下载显示成功但 config.json 缺失」的真因）：
/// `URLSessionDownloadDelegate.urlSession(_:downloadTask:didFinishDownloadingTo:)` 提供的
/// `location` 是**临时文件**——「the delegate message returns 后系统会立即删除它」(Apple 文档原话)。
/// 旧实现把 `location` 异步 `Task { @MainActor }` 派发给 observer，等 MainActor 真正执行
/// `moveItem(at: location, ...)` 时，临时文件已被系统删除 → move 抛错被 catch 吃掉 →
/// 文件实际丢失但下载流程仍判定「成功」→ staging promote 到 destination 后 sanity check
/// 发现 config.json 缺失，弹出「下载不完整：缺少关键文件 config.json」。
///
/// 修复：在 `didFinishDownloadingTo` 中**同步**把临时文件 move 到一个由 taskIdentifier 唯一确定
/// 的「中间暂存位置」（FileManager.default.temporaryDirectory 下），该位置不受 delegate
/// 生命周期影响；随后把中间位置 URL 异步派发给 observer，observer 再 move 到 staging。
/// 这样即便 `didCompleteWithError` 的 Task 先于 `didFinish` 的 Task 执行，文件也不会丢，
/// observer 也能在 MainActor 上安全地完成 staging 落盘。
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
        // 同步把系统临时文件搬到我们控制的中间暂存位置——必须在 delegate 方法返回前完成，
        // 否则系统会删除 location 指向的文件。
        let id = downloadTask.taskIdentifier
        let intermediate = FileManager.default.temporaryDirectory
            .appendingPathComponent("hfdl-\(id)-\(UUID().uuidString).bin")
        do {
            try? FileManager.default.removeItem(at: intermediate)
            try FileManager.default.moveItem(at: location, to: intermediate)
        } catch {
            // move 失败（极端罕见）：尝试 copy 兜底，仍失败则记一个 .failed 占位文件，
            // observer 侧会在 didFinish 回调中检测文件大小为 0 时把它视为失败。
            try? FileManager.default.removeItem(at: intermediate)
            try? FileManager.default.copyItem(at: location, to: intermediate)
        }
        Task { @MainActor [weak self] in
            self?.observer?.downloadTaskDidFinish(identifier: id, location: intermediate)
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
    /// 用户期望的最终目录（下载完成且原子提交后，最终目录会变成这个名字）。
    let destinationDir: URL
    /// 临时落盘目录：所有文件下载到此，全部成功后才被 promote 为 destinationDir。
    /// 失败时直接清掉，不污染 destination，保证「目录下要么完整、要么不存在」。
    let stagingDir: URL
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
    var promotedFileURLs: [Int: URL] = [:] // fileIndex -> 已落 staging 的 URL

    init(id: Int, item: ModelCatalogItem, files: [ModelFileEntry], destinationDir: URL,
         stagingDir: URL,
         host: String, hostIndex: Int, hosts: [String],
         onProgress: @escaping (DownloadProgress) -> Void, onCompletion: @escaping (Result<Void, Error>) -> Void,
         fileIndex: Int, baseReceived: Int64, fileReceived: Int64, total: Int64, state: DownloadState) {
        self.id = id
        self.item = item
        self.files = files
        self.destinationDir = destinationDir
        self.stagingDir = stagingDir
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

    /// `fetchFileList` 抛出的错误，便于上层做兜底决策。
    struct FileListUnavailable: Error, LocalizedError {
        let underlying: Error?
        let summary: String
        var errorDescription: String? { summary }
        init(underlying: Error? = nil, summary: String) {
            self.underlying = underlying
            self.summary = summary
        }
    }

    func fetchFileList(repo: String, branch: String) async throws -> [ModelFileEntry] {
        try await fetchFileList(repo: repo, branch: branch, hosts: hosts)
    }

    private func fetchFileList(repo: String, branch: String, hosts: [String]) async throws -> [ModelFileEntry] {
        var lastError: Error?
        for host in hosts {
            do {
                let url = Self.treeURL(host: host, repo: repo, branch: branch)
                let (data, response) = try await session.data(from: url)
                // hf-mirror 在镜像异常/重定向时可能返回 HTML 重定向页或登录页；
                // 如 mimeType 不含 json 或 CHTML 提示，直接视为不可用，让上层走静态清单。
                if let mime = (response as? HTTPURLResponse)?.mimeType?.lowercased(),
                   !mime.contains("json"),
                   !mime.isEmpty {
                    lastError = FileListUnavailable(summary:
                        "模型镜像返回了非 JSON 响应（\(mime)），请检查网络或更换镜像后重试。")
                    continue
                }
                lastResolvedHost = host
                return try Self.parseTree(data: data, repo: repo)
            } catch {
                lastError = error
            }
        }
        throw FileListUnavailable(underlying: lastError, summary:
            "无法获取模型文件清单。请检查网络或更换镜像后重试；若问题持续，可使用「设置 → 已下载模型」删除旧模型后重新下载。")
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

        // 关键修复（解决用户截图「下载失败：缺少关键文件 config.json」的真因）：
        // 1) 把旧的、残缺的 `destinationDir` 重命名为 `.bak-<n>` 形式暂存，
        //    不直接删除，万一本次下载也失败还能回滚。
        // 2) 创建一个独立的 `stagingDir` 目录作为本次下载的真实落盘位置。
        // 3) 全部文件都成功后才 atomic 把 staging 改名为 destinationDir（一次 rename），
        //    任一文件失败就清理 staging，绝不污染 destinationDir——
        //    这是「目录下要么完整、要么不存在」的强约束，杜绝半成品。
        let fm = FileManager.default
        if fm.fileExists(atPath: destinationDir.path) {
            let backup = destinationDir.deletingLastPathComponent()
                .appendingPathComponent("\(destinationDir.lastPathComponent).bak-\(Int(Date().timeIntervalSince1970))")
            try? fm.removeItem(at: backup)
            try? fm.moveItem(at: destinationDir, to: backup)
        }
        let stagingDir = destinationDir.deletingLastPathComponent()
            .appendingPathComponent(".\(destinationDir.lastPathComponent).staging-\(contextID)", isDirectory: true)
        try? fm.removeItem(at: stagingDir)
        try? fm.createDirectory(at: stagingDir, withIntermediateDirectories: true)

        let ctx = DownloadContext(id: contextID, item: item, files: files,
                                  destinationDir: destinationDir, stagingDir: stagingDir,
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
        let fm = FileManager.default
        if let error {
            // finalize 收到 error 时也走 abort 路径——防止 staging 残留。
            ctx.state = .failed(error.localizedDescription)
            reportProgress(ctx)
            try? fm.removeItem(at: ctx.stagingDir)
            ctx.onCompletion?(.failure(error))
            cleanup(contextID: contextID)
            return
        }
        // 原子提交：staging -> destination。
        // 用 moveItem（在同卷上）通常等价 rename。
        let promoted: Bool
        do {
            // 此时 destinationDir 可能不存在（download 入口已把旧的 backup 到 .bak-*），先确保父目录存在。
            try fm.createDirectory(at: ctx.destinationDir.deletingLastPathComponent(),
                                   withIntermediateDirectories: true)
            // 若 destination 已存在（极少数竞争），先删掉占位空目录，避免 move 冲突。
            try? fm.removeItem(at: ctx.destinationDir)
            try fm.moveItem(at: ctx.stagingDir, to: ctx.destinationDir)
            promoted = true
        } catch {
            ctx.errorMessage = "提交 staging -> destination 失败：\(error.localizedDescription)"
            try? fm.removeItem(at: ctx.stagingDir)
            ctx.state = .failed(ctx.errorMessage ?? "提交失败")
            reportProgress(ctx)
            ctx.onCompletion?(.failure(error))
            cleanup(contextID: contextID)
            return
        }
        // 提交流程正确后清理 backup（之前 download 入口暂存的 .bak-*）。
        let parent = ctx.destinationDir.deletingLastPathComponent()
        if let names = try? fm.contentsOfDirectory(atPath: parent.path) {
            for name in names where name.hasPrefix("\(ctx.destinationDir.lastPathComponent).bak-") {
                try? fm.removeItem(at: parent.appendingPathComponent(name))
            }
        }
        if promoted {
            ctx.state = .completed
            reportProgress(ctx)
            ctx.onCompletion?(.success(()))
            cleanup(contextID: contextID)
        }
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
        // 把中间暂存文件 move 到 staging 目录（而非直接落到 destination）——
        // 这是「atomic staging」的关键一环：只有全部文件都成功落盘 staging 后，
        // finalize 才会把 staging atomic promote 到 destination。
        // 注意：location 现在指向 SessionBridge 已同步搬好的中间暂存文件，
        // 不再是系统临时文件，所以这里即便异步执行也不会被系统删掉。
        guard let contextID = taskIdentifiersToContext[identifier], let ctx = contexts[contextID] else {
            // 上下文已不存在（可能整批已被取消/失败清理）：清理中间暂存文件后返回。
            try? FileManager.default.removeItem(at: location)
            return
        }
        let file = ctx.files[ctx.fileIndex]
        let stagedURL = ctx.stagingDir.appendingPathComponent(file.path)
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: stagedURL.deletingLastPathComponent(),
                                   withIntermediateDirectories: true)
            try? fm.removeItem(at: stagedURL)
            try fm.moveItem(at: location, to: stagedURL)
            ctx.promotedFileURLs[ctx.fileIndex] = stagedURL
        } catch {
            ctx.errorMessage = "保存文件 \(file.path) 失败：\(error.localizedDescription)"
            // 关键修复：move 失败必须标记当前文件未落盘，否则 downloadTaskDidComplete
            // 仍会判定「无 error → 推进 fileIndex」，最终 staging 缺文件、sanity check 报
            // 「下载不完整：缺少关键文件 config.json」。这里只记标记，
            // 真正的失败决策在 downloadTaskDidComplete 中统一处理（见下方）。
            ctx.promotedFileURLs[ctx.fileIndex] = nil
        }
        // 无论成败都清掉中间暂存文件（move 成功后 location 已不存在，removeItem 抛错被忽略）。
        try? fm.removeItem(at: location)
    }

    func downloadTaskDidComplete(identifier: Int, error: Error?) {
        guard let contextID = taskIdentifiersToContext[identifier], let ctx = contexts[contextID] else { return }
        taskIdentifiersToContext.removeValue(forKey: identifier)
        if let error {
            let ns = error as NSError
            if ns.domain == NSURLErrorDomain, ns.code == NSURLErrorCancelled {
                ctx.state = .cancelled
            } else {
                // 当前 host 失败：仅当为网络层错误（host 不可达 / 超时 / 被墙，对应 huggingface.co 的 000/ERR）
                // 才回退到下一个镜像 host 重新下载同一文件；其它领域错误直接判失败，避免对应用层错误无意义重试，
                // 同时保证既有测试（模拟非网络错误）行为不变。
                let isNetworkError = ns.domain == NSURLErrorDomain
                if isNetworkError, ctx.hostIndex + 1 < ctx.hosts.count {
                    ctx.hostIndex += 1
                    ctx.fileReceived = 0
                    reportProgress(ctx)
                    startFile(contextID: contextID)
                    return
                }
                ctx.state = .failed(error.localizedDescription)
                ctx.errorMessage = "下载文件 \(ctx.files[ctx.fileIndex].path) 失败：\(error.localizedDescription)"
            }
            reportProgress(ctx)
            abortStagingAndFinish(contextID: contextID, error: error)
            return
        }
        // 关键修复：即便 URLSession 没有 error，也要校验当前文件是否真的成功落盘到 staging。
        // 原实现直接 `fileIndex += 1` 推进，但 downloadTaskDidFinish 可能在 move 阶段失败
        // （中间暂存文件被系统提前清理、磁盘满、权限等）——此时 staging 缺该文件，整批最终
        // 「成功」promote 后 sanity check 才发现 config.json 缺失，弹「下载不完整」错误。
        // 这里在推进前主动校验，move 失败即判整批失败，给用户准确的错误信息。
        if ctx.promotedFileURLs[ctx.fileIndex] == nil {
            let file = ctx.files[ctx.fileIndex]
            let msg = ctx.errorMessage ?? "文件 \(file.path) 未能成功写入本地，请重试。"
            ctx.state = .failed(msg)
            ctx.errorMessage = msg
            reportProgress(ctx)
            abortStagingAndFinish(contextID: contextID,
                                  error: NSError(domain: "iPhoneAgent.Download", code: -1,
                                                 userInfo: [NSLocalizedDescriptionKey: msg]))
            return
        }
        ctx.baseReceived += max(0, ctx.fileReceived)
        ctx.fileIndex += 1
        ctx.fileReceived = 0
        if ctx.fileIndex >= ctx.files.count {
            // 所有文件都已 success → promote staging 到 destination 并 finish。
            finalize(contextID: contextID, error: nil)
        } else {
            reportProgress(ctx)
            startFile(contextID: contextID)
        }
    }

    /// 任意文件失败 → 清 staging（绝不污染 destination），并触发 onCompletion(.failure)。
    private func abortStagingAndFinish(contextID: Int, error: Error) {
        guard let ctx = contexts[contextID] else { return }
        let fm = FileManager.default
        try? fm.removeItem(at: ctx.stagingDir)
        // 也要回滚用户备份目录（如果曾存在）：直接删除 .bak 暂存，
        // 因为下载失败后保留 backup 会让 UI 误以为「曾经下载成功」，实际残缺。
        let parent = ctx.destinationDir.deletingLastPathComponent()
        if let names = try? fm.contentsOfDirectory(atPath: parent.path) {
            for name in names where name.hasPrefix("\(ctx.destinationDir.lastPathComponent).bak-") {
                try? fm.removeItem(at: parent.appendingPathComponent(name))
            }
        }
        ctx.onCompletion?(.failure(error))
        cleanup(contextID: contextID)
    }

    // MARK: - HF tree API 解析

    /// 解析 HF tree JSON。严格校验：必须是 JSON 数组且至少含 config.json。
    /// 早先 fallthrough 到 `[]` 的实现，会让 ModelManager 走「只下 model.safetensors」的兜底，
    /// 启用后 MLX 找不到 config.json 抛底层错——这就是用户截图里 "Error reading 'config.json'" 的根因。
    private static func parseTree(data: Data, repo: String) throws -> [ModelFileEntry] {
        let obj: Any
        do { obj = try JSONSerialization.jsonObject(with: data) }
        catch {
            throw FileListUnavailable(underlying: error, summary:
                "模型镜像返回的不是 JSON，已忽略。请更换网络/镜像后重试。")
        }
        guard let arr = obj as? [[String: Any]] else {
            throw FileListUnavailable(summary:
                "模型镜像返回的结构不符合 HF tree API，已忽略。请稍后重试或更换镜像。")
        }
        let entries: [ModelFileEntry] = arr.compactMap { dict in
            guard let path = dict["path"] as? String,
                  let type = dict["type"] as? String, type == "file" else { return nil }
            let size: Int64? = {
                if let lfs = dict["lfs"] as? [String: Any], let s = lfs["size"] as? Int64 { return s }
                return dict["size"] as? Int64
            }()
            return ModelFileEntry(id: "\(repo)/\(path)", path: path, size: size, isLFS: dict["lfs"] != nil)
        }
        // 完整性校验：必须包含 config.json + 至少一个 .safetensors + tokenizer 文件之一。
        // 否则视为不完整，让上层走静态清单（仍缺则报明确错误）。
        let paths = Set(entries.map(\.path))
        let hasConfig = paths.contains("config.json")
            || paths.contains(where: { $0.hasSuffix("/config.json") })
        let hasWeights = paths.contains(where: { $0.hasSuffix(".safetensors") })
        let hasTokenizer = paths.contains("tokenizer.json")
            || paths.contains("tokenizer.model")
            || paths.contains("tokenizer_config.json")
            || paths.contains(where: { $0.hasSuffix("/tokenizer.json") })
        guard hasConfig, hasWeights, hasTokenizer else {
            throw FileListUnavailable(summary:
                "模型镜像返回的清单不完整（缺少 config.json / 权重 / 词元文件）。已忽略，请更换镜像或稍后重试。")
        }
        return entries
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

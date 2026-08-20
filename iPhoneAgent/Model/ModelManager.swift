// iPhoneAgent · Model Layer
// 模型状态单一真相源（@MainActor ObservableObject）：目录 / 进度 / 已下载 / 启用态 / 持久化 / 编排下载。

import Foundation

@MainActor final class ModelManager: ObservableObject {
    static let shared = ModelManager()

    @Published private(set) var catalog: [ModelCatalogItem] = ModelCatalog.all
    @Published private(set) var progress: [String: DownloadProgress] = [:]
    @Published private(set) var downloaded: [DownloadedModel] = []
    @Published private(set) var enabledModelID: String?
    @Published private(set) var engineDisplayName: String = "未启用本地模型"
    @Published var notice: String?

    /// 当前启用模型的后台预加载状态。UI 可据此展示「预加载中…」提示。
    @Published private(set) var preloadState: PreloadState = .idle
    /// 后台预加载任务的句柄，便于切模型时取消旧任务、避免重复加载浪费资源。
    private var preloadTask: Task<Void, Never>?

    let downloader: ModelDownloading

    private let fileManager: FileManager
    private let defaults: UserDefaults
    private let modelsRoot: URL
    private var activeHandles: [String: DownloadHandle] = [:]

    /// 后台预加载状态枚举。
    enum PreloadState: Equatable {
        case idle
        case loading(modelID: String)
        case ready(modelID: String)
        case failed(modelID: String, message: String)
    }

    init(downloader: ModelDownloading? = nil,
         fileManager: FileManager = .default,
         defaults: UserDefaults = .standard,
         modelsRoot: URL? = nil) {
        self.downloader = downloader ?? URLSessionModelDownloadManager.shared
        self.fileManager = fileManager
        self.defaults = defaults
        let root = modelsRoot
            ?? fileManager.urls(for: .documentDirectory, in: .userDomainMask).first?
                .appendingPathComponent("models", isDirectory: true)
            ?? fileManager.temporaryDirectory.appendingPathComponent("models")
        self.modelsRoot = root
        self.engineDisplayName = "未启用本地模型"
        self.loadPersisted()
        self.syncEngineLabel()
        // app 启动后如果之前已启用本地模型，延迟几秒再在后台预加载：
        // 1) 避开 app 启动期的内存峰值（SwiftUI 首帧渲染 + 各种初始化同时进行，
        //    此时再叠加数 GB 的模型加载极易触发 jetsam OOM → 启动即闪退）；
        // 2) 延迟后 app 已稳定，加载成功率更高；
        // 3) 实际加载在 Task.detached 后台线程执行（见 startPreloadingEnabledModel），
        //    不阻塞主线程，UI 无卡顿。
        if enabledModelID != nil {
            Task { [weak self] in
                try? await Task.sleep(nanoseconds: 3_000_000_000) // 延迟 3 秒
                guard let self, !Task.isCancelled else { return }
                self.startPreloadingEnabledModel()
            }
        }
    }

    // MARK: - 下载编排

    func startDownload(_ item: ModelCatalogItem) {
        guard progress[item.id]?.state != .downloading,
              progress[item.id]?.state != .fetchingList else { return }
        progress[item.id] = DownloadProgress(itemID: item.id, receivedBytes: 0,
            totalBytes: item.sizeBytes, fileIndex: 0, fileCount: 1, state: .fetchingList,
            speedBytesPerSec: 0, errorMessage: nil)
        Task {
            let effectiveHosts = await downloader.probeHosts(
                [ModelCatalog.primaryHost, ModelCatalog.fallbackHost],
                repo: item.repo, branch: "main")
            // 关键修复：网络失败时回退到 catalog 内嵌的离线预期清单，而不是只下一个 model.safetensors。
            // 原行为正是用户上一截图"下载失败：缺少关键文件 config.json"的根本来源之一
            // —— 静默 fallback 漏了 config.json / tokenizer.json / 词元文件；MLX 加载时找不到 config.json 即报底层错。
            //
            // 解析顺序：
            //   1) 优先 fetchFileList 拿到真实 LFS size（用于下载进度展示更精确）；
            //   2) 失败时回退到 item.expectedFiles（来自真实 tree API 已写死的清单）；
            //   3) 内嵌清单也空的话直接报明确失败，不再静默。
            let files: [ModelFileEntry]
            do {
                files = try await downloader.fetchFileList(repo: item.repo, branch: "main")
            } catch let dlErr as URLSessionModelDownloadManager.FileListUnavailable {
                let fallback = ModelCatalog.expectedFileEntries(for: item)
                if fallback.isEmpty {
                    progress[item.id] = DownloadProgress(itemID: item.id, receivedBytes: 0,
                        totalBytes: 0, fileIndex: 0, fileCount: 1,
                        state: .failed(dlErr.summary), speedBytesPerSec: 0,
                        errorMessage: dlErr.summary)
                    return
                }
                files = fallback
            } catch {
                let fallback = ModelCatalog.expectedFileEntries(for: item)
                if fallback.isEmpty {
                    progress[item.id] = DownloadProgress(itemID: item.id, receivedBytes: 0,
                        totalBytes: 0, fileIndex: 0, fileCount: 1,
                        state: .failed(error.localizedDescription), speedBytesPerSec: 0,
                        errorMessage: error.localizedDescription)
                    return
                }
                files = fallback
            }
            guard !Task.isCancelled else { return }
            // 重新下载前，**主动清空 destination 目录**——即便当前从未分片确认 atomic 之前
            // 的残缺文件已被使用过，UI 上仍可能存在旧 session 留下的目录。
            // 这是「要么完整、要么不存在」承诺的入口防护层。
            let dir = destinationDir(for: item.id)
            try? fileManager.removeItem(at: dir)
            let handle = downloader.download(item: item, files: files, destinationDir: dir, hosts: effectiveHosts,
                onProgress: { [weak self] p in
                    Task { @MainActor in self?.progress[item.id] = p }
                },
                onCompletion: { [weak self] result in
                    Task { @MainActor in self?.handleDownloadCompletion(itemID: item.id, result: result) }
                })
            activeHandles[item.id] = handle
        }
    }

    func cancelDownload(_ id: String) {
        activeHandles[id]?.cancel()
    }

    func retryDownload(_ id: String) {
        guard let item = catalog.first(where: { $0.id == id }) else { return }
        startDownload(item)
    }

    private func handleDownloadCompletion(itemID: String, result: Result<Void, Error>) {
        activeHandles.removeValue(forKey: itemID)
        switch result {
        case .success:
            // 下载成功 → destination 是 atomic promote 后的完整目录——
            // 上层 URLSessionModelDownloadManager 已经把残留 backup 清掉。
            // 这里再做一次 content-level sanity check：
            // - 关键文件必须存在（防御 download path 之外的破坏）；
            // - config.json 不能是被镜像 404 → 重定向到 HTML 登录页的产物（典型 <!DOCTYPE html> 起始）。
            let dir = destinationDir(for: itemID)
            if let missing = firstMissingCriticalFile(at: dir.path) {
                let msg = "下载不完整：缺少关键文件 \(missing)。请删除该模型后重新下载。"
                try? fileManager.removeItem(at: dir)
                if enabledModelID == itemID { enabledModelID = nil }
                downloaded.removeAll { $0.id == itemID }
                EngineSettings.shared.active = .apple
                persistEnabled()
                persistDownloaded()
                progress[itemID] = DownloadProgress(itemID: itemID, receivedBytes: 0, totalBytes: 0,
                    fileIndex: 0, fileCount: 1, state: .failed(msg), speedBytesPerSec: 0,
                    errorMessage: msg)
                notice = msg
                return
            }
            if let badContent = firstInvalidCriticalContent(at: dir.path) {
                let msg = "下载内容校验失败：关键文件 \(badContent) 不是预期的有效文件（可能是镜像重定向或内容截断）。请删除该模型后重新下载。"
                try? fileManager.removeItem(at: dir)
                if enabledModelID == itemID { enabledModelID = nil }
                downloaded.removeAll { $0.id == itemID }
                EngineSettings.shared.active = .apple
                persistEnabled()
                persistDownloaded()
                progress[itemID] = DownloadProgress(itemID: itemID, receivedBytes: 0, totalBytes: 0,
                    fileIndex: 0, fileCount: 1, state: .failed(msg), speedBytesPerSec: 0,
                    errorMessage: msg)
                notice = msg
                return
            }
            let size = sizeOnDisk(itemID)
            let model = DownloadedModel(id: itemID, catalogItemID: itemID, directoryName: itemID,
                                        sizeBytes: size, downloadedAt: Date(), isEnabled: false, loadError: nil)
            if let idx = downloaded.firstIndex(where: { $0.id == itemID }) {
                downloaded[idx] = model
            } else {
                downloaded.append(model)
            }
            progress[itemID] = DownloadProgress(itemID: itemID, receivedBytes: 0, totalBytes: 0,
                fileIndex: 0, fileCount: 1, state: .completed, speedBytesPerSec: 0, errorMessage: nil)
            persistDownloaded()
        case .failure(let err):
            if let ns = err as NSError?, ns.domain == NSURLErrorDomain, ns.code == NSURLErrorCancelled {
                progress[itemID] = DownloadProgress(itemID: itemID, receivedBytes: 0, totalBytes: 0,
                    fileIndex: 0, fileCount: 1, state: .cancelled, speedBytesPerSec: 0, errorMessage: nil)
                return
            }
            // 真失败：atomic staging 已经清干净 destination，绝不出现"半成品"。
            // 此时给用户的错误信息要更丰富（包含原始错误），方便定位是网络还是镜像。
            let friendly = friendlyFailureMessage(for: err)
            progress[itemID] = DownloadProgress(itemID: itemID, receivedBytes: 0, totalBytes: 0,
                fileIndex: 0, fileCount: 1, state: .failed(friendly), speedBytesPerSec: 0,
                errorMessage: friendly)
            notice = friendly
        }
    }

    /// 把底层网络/协议错误翻译成更可读的提示。
    private func friendlyFailureMessage(for err: Error) -> String {
        let ns = err as NSError
        if ns.domain == NSURLErrorDomain {
            switch ns.code {
            case NSURLErrorTimedOut: return "下载超时：请检查网络或更换 Wi-Fi 后重试。"
            case NSURLErrorCannotConnectToHost, NSURLErrorCannotFindHost:
                return "无法连接到模型镜像：请检查网络后重试。"
            case NSURLErrorNetworkConnectionLost:
                return "网络连接中断：请保持网络稳定后重新下载。"
            case NSURLErrorNotConnectedToInternet:
                return "设备离线：请连接网络后重新下载。"
            default: break
            }
        }
        return "下载失败：\(err.localizedDescription)。请稍后重试。"
    }

    /// 内容级 sanity check：关键文件不能是 HTML / 纯文本。专治镜像 404/重定向到登录页的伪装。
    /// 返回首个「内容不对劲」的关键文件名，否则 nil。
    private func firstInvalidCriticalContent(at directoryPath: String) -> String? {
        let dir = URL(fileURLWithPath: directoryPath, isDirectory: true)
        let configURL = dir.appendingPathComponent("config.json")
        guard let data = try? Data(contentsOf: configURL), let s = String(data: data.prefix(256), encoding: .utf8) else {
            return nil // 文件读不出视为「内容异常但不是 HTML/文本」，交由 MLX 加载器报错；这里不阻断。
        }
        let trimmed = s.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if trimmed.hasPrefix("<") || trimmed.hasPrefix("<?xml") || trimmed.contains("<!doctype html") {
            return "config.json"
        }
        // 同时检查 config.json 必须能解析为合法 JSON。
        if (try? JSONSerialization.jsonObject(with: data, options: [])) == nil {
            return "config.json"
        }
        // 至少一个 *.safetensors 不能太小（典型 404 HTML 重定向页只有几 KB，权重至少 100MB+）。
        if let entries = try? fileManager.contentsOfDirectory(at: dir,
                                                             includingPropertiesForKeys: [.fileSizeKey]) {
            for entry in entries where entry.lastPathComponent.hasSuffix(".safetensors") {
                let size = (try? entry.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                if size < 100_000 { return entry.lastPathComponent }
            }
        }
        return nil
    }

    // MARK: - 文件 / 目录

    func destinationDir(for id: String) -> URL {
        modelsRoot.appendingPathComponent(id, isDirectory: true)
    }

    func weightsPath(for id: String) -> String? {
        let dir = destinationDir(for: id)
        guard fileManager.fileExists(atPath: dir.path) else { return nil }
        // 关键：保证返回的是绝对路径。
        // Foundation 的 `URL.path` 在 `~`/`/` 开头的 URL 上返回绝对路径；当沙盒 `documentsDirectory`
        // URL 被串化后 .path 也应是绝对路径。下面再防御性归一一次，避免 MLX 内部以
        // `URL.relativePath` 重组路径时报成 'for model models/<id>' 找不到 config.json。
        let raw = dir.path
        if raw.hasPrefix("/") { return raw }
        let resolved = (fileManager.currentDirectoryPath as NSString)
            .appendingPathComponent(raw)
        return resolved
    }

    func isDownloaded(_ id: String) -> Bool {
        downloaded.contains { $0.id == id }
            && fileManager.fileExists(atPath: destinationDir(for: id).path)
    }

    func sizeOnDisk(_ id: String) -> Int64 {
        let dir = destinationDir(for: id)
        guard fileManager.fileExists(atPath: dir.path) else { return 0 }
        return (try? enumerateSize(at: dir)) ?? 0
    }

    private func enumerateSize(at url: URL) throws -> Int64 {
        let contents = try fileManager.contentsOfDirectory(at: url,
            includingPropertiesForKeys: [.fileSizeKey, .isDirectoryKey])
        var total: Int64 = 0
        for file in contents {
            let vals = try file.resourceValues(forKeys: [.fileSizeKey, .isDirectoryKey])
            if vals.isDirectory == true {
                total += try enumerateSize(at: file)
            } else {
                total += Int64(vals.fileSize ?? 0)
            }
        }
        return total
    }

    // MARK: - 启用 / 禁用

    func enable(_ id: String) throws {
        // 启用操作只应改变"启用标记"，绝不允许删除/移除任何已下载模型。
        // 只要模型在 downloaded 列表里就照常启用；权重目录缺失或 MLX 未链接
        // 只在 notice 中提示，真正的加载错误推迟到推理时再报，杜绝"启用=删除"的观感。
        guard let model = downloaded.first(where: { $0.id == id }) else {
            // 列表里没有该模型（理论上 UI 不会触发，因为按钮只对 downloaded 里的模型渲染）。
            // 此处仍抛错以便上层感知，但绝不会删除任何文件。
            throw AgentError.invalidArgument("模型 \(id) 不存在或未下载")
        }
        // 0) 启用前先做关键文件完整性预检；缺失时拒绝启用并给可操作提示，
        //    避免「启用后推理抛 config.json 缺失」的根因再次出现。
        //    列表里可能保留脏数据 → 用户先删除再重新下载。
        if let path = weightsPath(for: id),
           let missing = firstMissingCriticalFile(at: path) {
            let msg = "「\(model.directoryName)」权重文件不完整（缺失 \(missing)），无法启用。请到「设置 → 已下载模型」删除该模型后重新下载。"
            // 标记为不可用而不删除目录，让用户自行决定。
            downloaded.removeAll { $0.id == id }
            persistDownloaded()
            refreshDownloaded()
            notice = msg
            // 清除可能存在的旧激活态，避免「内存里仍然把残缺模型当启用引擎」。
            if enabledModelID == id {
                enabledModelID = nil
                persistEnabled()
            }
            if case .local(let activeID) = EngineSettings.shared.active, activeID == id {
                EngineSettings.shared.active = .apple
            }
            syncEngineLabel()
            throw AgentError.persistenceFailed(msg)
        }

        // 1) 同步持久化的引擎选择：保证 EngineSettings.active 与 ModelManager.enabledModelID 严格一致。
        // 不论 enabledModelID 当前值（如 .apple、另一个 .local(...)），都要切到这次的 id。
        EngineSettings.shared.active = .local(modelID: id)
        // 2) 更新 downloaded 列表中只对本次 id 的 isEnabled = true。
        var next = downloaded
        var changed = false
        for i in next.indices where next[i].isEnabled != (next[i].id == id) {
            next[i].isEnabled = (next[i].id == id)
            changed = true
        }
        if changed { downloaded = next }
        enabledModelID = id
        // 3) 给出明确的成功反馈，并区分推理可用性。
        if isMLXLinked, let path = weightsPath(for: id) {
            // 完整性预检：MLX 加载需要目录内包含 config.json / tokenizer.json / 至少一个 *.safetensors。
            // 若缺失任何关键文件，提示用户重新下载，避免在 generate 时 MLX 抛难懂的相对路径异常。
            if let missing = firstMissingCriticalFile(at: path) {
                notice = "已启用「\(model.directoryName)」，但权重文件不完整（缺失 \(missing)）。请删除后重新下载该模型。"
            } else {
                notice = "已启用「\(model.directoryName)」。新对话将使用该模型进行端侧推理。"
            }
        } else if weightsPath(for: id) == nil {
            notice = "已启用「\(model.directoryName)」，但未找到权重目录，推理时可能会失败，请确认模型文件完整。"
        } else {
            #if targetEnvironment(simulator)
            notice = "已启用「\(model.directoryName)」。iOS 模拟器不支持 MLX 推理（Metal GPU 限制），请连接 iPhone 真机使用本地模型。"
            #else
            notice = "已启用「\(model.directoryName)」。当前构建未集成 MLX 推理内核，本地模型暂无法运行；请在 Xcode 添加 mlx-swift-lm 与 swift-transformers 并勾选 MLXLLM/MLXLMCommon/Tokenizers。"
            #endif
        }
        persistEnabled()
        persistDownloaded()
        syncEngineLabel()
        // 4) 启动后台预加载：模型启用后立即在后台调用 MLX load 把 ModelContainer 缓存好，
        // 用户进聊天界面第一次发消息时无需再等几秒到几十秒的加载时间（4-bit 大模型首次加载开销大）。
        // preloader 内部会复用 MLXRuntimeCache actor，加载完成后 ChatManager 直接 isReady()=true 即可用。
        startPreloadingEnabledModel()
    }

    // MARK: - 后台预加载

    /// 启动后台预加载当前启用的模型。切模型时旧任务会被取消，避免重复加载浪费资源。
    ///
    /// 关键实现细节：用 `Task.detached(priority: .utility)` 而非普通 `Task { }`——
    /// 普通创建的 Task 会继承当前 actor 上下文（ModelManager 是 @MainActor），
    /// 加载流程的同步部分（构造、文件预检等）会占用主线程；而 `Task.detached`
    /// 不继承任何 actor 上下文，整个加载流程在全局并发线程池的后台线程执行，
    /// 主线程完全不被占用（用户要求「放在后台异步线程预加载」）。
    /// 状态更新通过 `await MainActor.run` 回主线程（@Published 属性必须在 MainActor 上写）。
    func startPreloadingEnabledModel() {
        // 取消上一次仍在进行中的预加载
        preloadTask?.cancel()

        guard let id = enabledModelID,
              let path = weightsPath(for: id) else {
            preloadState = .idle
            return
        }

        preloadState = .loading(modelID: id)
        let modelID = id
        preloadTask = Task.detached(priority: .utility) { [weak self] in
            // 模拟器/未链接 MLX：load() 会立即抛 engineUnavailable，UI 走对应文案。
            // 这里不吞错，捕获后写到 preloadState.failed 让上层展示。
            do {
                let engine = GemmaMLXEngine(weightsPath: path)
                if !(await engine.isReady()) {
                    try await engine.load()
                }
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    self?.preloadState = .ready(modelID: modelID)
                }
            } catch is CancellationError {
                // 被取消时静默，不覆盖状态（用户已切到新模型，会被新任务的 loading/ready 覆盖）
                return
            } catch {
                guard !Task.isCancelled else { return }
                let msg = (error as? AgentError)?.errorDescription ?? error.localizedDescription
                await MainActor.run {
                    self?.preloadState = .failed(modelID: modelID, message: msg)
                }
            }
        }
    }

    /// 用户主动禁用 / 切换到 Apple 模型时调用：取消后台预加载任务，释放资源。
    func cancelPreload() {
        preloadTask?.cancel()
        preloadTask = nil
        preloadState = .idle
    }

    /// 检查模型目录下 MLX 加载所需的最关键文件：
    /// - config.json（架构与生成参数）
    /// - tokenizer.json 或 tokenizer.model（BPE 词元）
    /// - *.safetensors（权重；存在任一分片即可认为权重层有效）
    /// 返回首个缺失的关键文件名；都齐全则返回 nil。
    private func firstMissingCriticalFile(at directoryPath: String) -> String? {
        let dir = URL(fileURLWithPath: directoryPath, isDirectory: true)
        let hasConfig = fileManager.fileExists(atPath: dir.appendingPathComponent("config.json").path)
        if !hasConfig { return "config.json" }
        let hasTokenizer = fileManager.fileExists(atPath: dir.appendingPathComponent("tokenizer.json").path)
            || fileManager.fileExists(atPath: dir.appendingPathComponent("tokenizer.model").path)
            || fileManager.fileExists(atPath: dir.appendingPathComponent("tokenizer_config.json").path)
        if !hasTokenizer { return "tokenizer.json" }
        // 权重：存在任一 .safetensors 即可；标准 MLX 仓库一般会拆成多个分片 (model-00001-of-00002.safetensors ...)。
        let contents = (try? fileManager.contentsOfDirectory(atPath: dir.path)) ?? []
        let hasWeights = contents.contains { $0.hasSuffix(".safetensors") }
        if !hasWeights { return "*.safetensors" }
        return nil
    }

    func disable(_ id: String) {
        if enabledModelID == id { enabledModelID = nil }
        if case .local(let activeID) = EngineSettings.shared.active, activeID == id {
            EngineSettings.shared.active = .apple
        }
        var next = downloaded
        if let idx = next.firstIndex(where: { $0.id == id }) { next[idx].isEnabled = false }
        downloaded = next
        notice = nil
        persistEnabled()
        persistDownloaded()
        syncEngineLabel()
        // 取消该模型的后台预加载，避免无效加载浪费资源
        cancelPreload()
    }

    // MARK: - 删除

    func delete(_ id: String) throws {
        if enabledModelID == id { disable(id) }
        let dir = destinationDir(for: id)
        if fileManager.fileExists(atPath: dir.path) {
            do {
                try fileManager.removeItem(at: dir)
            } catch {
                throw AgentError.persistenceFailed("删除模型目录失败：\(error.localizedDescription)")
            }
        }
        downloaded.removeAll { $0.id == id }
        progress.removeValue(forKey: id)
        persistDownloaded()
        syncEngineLabel()
    }

    // MARK: - 持久化 / 标签

    private func loadPersisted() {
        enabledModelID = ModelPersistence.loadEnabledID(from: defaults)
        downloaded = ModelPersistence.loadDownloaded(from: defaults)
        refreshDownloaded()
        // 启动时一次性自检：恢复 enabledModelID 后，若其目录已不存在或关键文件缺失，
        // 应主动清掉启用态与 EngineSettings.active，避免后续 resolve 走死路抛
        // "MLX 模型加载失败：Error reading 'config.json' for model 'models/...'"。
        if let id = enabledModelID, let path = weightsPath(for: id) {
            if firstMissingCriticalFile(at: path) != nil {
                notice = "上次启用的本地模型文件不完整，请重新下载后再启用。"
                disable(id)
            }
        } else if let id = enabledModelID {
            // 目录已被删（refreshDownloaded 会把它从 downloaded 中清除）。
            notice = "上次启用的本地模型已丢失，请重新下载。"
            disable(id)
        }
    }

    private func refreshDownloaded() {
        var valid: [DownloadedModel] = []
        for m in downloaded where fileManager.fileExists(atPath: destinationDir(for: m.id).path) {
            valid.append(m)
        }
        if valid.count != downloaded.count {
            downloaded = valid
            if let e = enabledModelID, !valid.contains(where: { $0.id == e }) {
                enabledModelID = nil
                persistEnabled()
            }
            persistDownloaded()
        }
    }

    private func persistEnabled() {
        ModelPersistence.saveEnabledID(enabledModelID, to: defaults)
    }

    private func persistDownloaded() {
        ModelPersistence.saveDownloaded(downloaded, to: defaults)
    }

    private func syncEngineLabel() {
        if let id = enabledModelID, isDownloaded(id), let path = weightsPath(for: id) {
            engineDisplayName = GemmaMLXEngine(weightsPath: path).displayName
        } else {
            engineDisplayName = "未启用本地模型"
        }
    }
}

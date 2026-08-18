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

    let downloader: ModelDownloading

    private let fileManager: FileManager
    private let defaults: UserDefaults
    private let modelsRoot: URL
    private var activeHandles: [String: DownloadHandle] = [:]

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
            let files: [ModelFileEntry]
            do {
                files = try await downloader.fetchFileList(repo: item.repo, branch: "main")
            } catch {
                files = [ModelFileEntry(id: "\(item.repo)/model.safetensors",
                                        path: "model.safetensors", size: item.sizeBytes, isLFS: true)]
            }
            guard !Task.isCancelled else { return }
            let dir = destinationDir(for: item.id)
            try? fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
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
            } else {
                progress[itemID] = DownloadProgress(itemID: itemID, receivedBytes: 0, totalBytes: 0,
                    fileIndex: 0, fileCount: 1, state: .failed(err.localizedDescription),
                    speedBytesPerSec: 0, errorMessage: err.localizedDescription)
            }
        }
    }

    // MARK: - 文件 / 目录

    func destinationDir(for id: String) -> URL {
        modelsRoot.appendingPathComponent(id, isDirectory: true)
    }

    func weightsPath(for id: String) -> String? {
        let dir = destinationDir(for: id)
        return fileManager.fileExists(atPath: dir.path) ? dir.path : nil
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
        if enabledModelID == id { return }   // 已启用，幂等返回
        var next = downloaded
        for i in next.indices { next[i].isEnabled = (next[i].id == id) }
        downloaded = next
        enabledModelID = id
        EngineSettings.shared.active = .local(modelID: id)
        // 给出明确的成功反馈，并区分推理可用性。
        if isMLXLinked, weightsPath(for: id) != nil {
            notice = "已启用「\(model.directoryName)」。新对话将使用该模型进行端侧推理。"
        } else if weightsPath(for: id) == nil {
            notice = "已启用「\(model.directoryName)」，但未找到权重目录，推理时可能会失败，请确认模型文件完整。"
        } else {
            notice = "已启用「\(model.directoryName)」。当前构建未集成 MLX 推理内核，本地模型暂无法运行；请在 Xcode 添加 mlx-swift-lm 与 swift-transformers 并勾选 MLXLLM/MLXLMCommon/Tokenizers。"
        }
        persistEnabled()
        persistDownloaded()
        syncEngineLabel()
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

# 设计文档 · 设置页 — 本地模型（Google Gemma 4）下载与管理

> 版本：v1.0 · 语言：简体中文 · 架构师：高见远（software-architect） · 状态：待评审
> 关联 PRD：`docs/prd-settings-model-download.md`
> 约定：本设计全部基于真实工程文件（`AppEnvironment` / `ChatManager` / `LocalModelEngine` / `GemmaMLXEngine` / `MockModelEngine` / `ConversationListView` 等），不臆造接口。

---

## 0. 设计要点速览（给评审者）

| 项 | 结论 |
| --- | --- |
| 引擎运行时切换 | 引入 `ModelManager`（单一真相源，`@MainActor ObservableObject`）+ `AppEnvironment.currentEngine` 计算属性；`ChatManager` 在**构造时**注入 `currentEngine`，已持有的 `engine`(let) 不变 → **既有对话零侵入**。 |
| 沙盒目录 | `Documents/models/<modelId>/`，`<modelId>` = HF repo 末段（如 `gemma-4-e4b-4bit`）；`GemmaMLXEngine.init(weightsPath:)` 接收该绝对目录。 |
| `load()` 参数 | **不改协议**。`GemmaMLXEngine` 在 `init(weightsPath:)` 保存路径，`load()` 使用 `self.weightsPath`（满足 "先设目标目录再 load"）。 |
| 启用态持久化 | `UserDefaults` 持久化 `enabledModelID` 与已下载元数据；默认构建（`ENABLE_GEMMA_MLX=NO`）可下载/标记启用，但 `currentEngine` 永远返回 `MockModelEngine()` 并提示需在 Xcode 开启宏。 |
| 编译守卫 | 仅 `GemmaMLXEngine.swift` 与 `AppEnvironment.currentEngine` 使用 `#if ENABLE_GEMMA_MLX`；下载管理器 / 目录 / 状态管理 / UI **永不 import mlx-swift**。 |
| 下载实现 | `URLSession` 前台下载 + `resumeData` 断点续传；`URLSessionProtocol` 作为可 Mock 的 seam，单测注入 `MockURLSession`。 |
| 测试 | 现有 26 测试全绿（含 `GemmaMLXEngine()` 无参调用）；新增下载管理器 / 状态机 / 目录单测，全绿。 |

---

## 1. 实现方案（Implementation Approach）

### 1.1 核心难点

1. **引擎运行时切换**：`AppEnvironment.engine` 当前为 `let`，`init` 时按 `ENABLE_GEMMA_MLX` 固定，运行期无法在 Gemma↔Mock 间切换；且 `ChatManager` 以 `let` 持有引擎。
2. **编译期 vs 运行期解耦**：默认构建不得拉 `mlx-swift`，但又要让用户能下载、标记启用、跨重启恢复，且真实推理仅在 `ENABLE_GEMMA_MLX=YES` 时生效。
3. **大文件可靠下载**：权重分片数百 MB~GB，需进度聚合、取消、失败重试、断点续传，且可脱离真实网络做单测。
4. **Xcode 26 约束**：UI 用 `ObservableObject`+`@Published`（不用 `@Observable`），单测用 `@MainActor`；`xcodebuild test` 必须全绿且不改 pbxproj。

### 1.2 框架 / 库选型

| 关注点 | 选型 | 理由 |
| --- | --- | --- |
| UI 框架 | SwiftUI + `ObservableObject`/`@Published` | 与现有 `ConversationListView`/`ChatView` 一致，规避 Xcode 26 下 `@Observable` 崩溃。 |
| 下载 | `Foundation.URLSession`（前台 + `URLSessionDownloadDelegate` + `resumeData`） | PRD 硬性要求：纯 Swift/Foundation，不依赖 `mlx-swift`，可 Mock 单测。 |
| 可测试性 seam | `URLSessionProtocol`（包装 `URLSession` 少量方法）+ `MockURLSession` | 让 `URLSessionModelDownloadManager` 可被 `MockURLSession` 注入，覆盖成功/取消/重试/聚合。 |
| 状态管理 | `ModelManager`（`@MainActor ObservableObject`） | 模型状态的唯一真相源，向 UI 暴露 `@Published`，向 `AppEnvironment` 暴露 `currentEngine`。 |
| 真实推理（可选） | `mlx-swift`（SPM，仅 `ENABLE_GEMMA_MLX=YES` 时添加） | 默认构建不引入；本设计只留 `#if` 守卫与桩。 |
| 持久化 | `UserDefaults` + 沙盒文件探测 | 启用态 / 已下载元数据跨重启恢复；无需额外依赖。 |

### 1.3 架构模式

保持现有分层（Model / Agent / Services / UI / App），**新增模型管理层**挂于 `App` 层单例下：

```
UI (SettingsView / ModelCatalogView / ModelDownloadRow / DownloadedModelsView)
  │  持有 @StateObject AppEnvironment.shared.modelManager
  ▼
App (AppEnvironment.currentEngine → ModelManager)
  ▼
Model (ModelManager → ModelDownloading / ModelCatalog / GemmaMLXEngine / MockModelEngine)
  ▼
Foundation (URLSession / FileManager / UserDefaults)
```

设计原则：**既有 `ChatManager`/`ChatView`/`ConversationListView` 业务逻辑不改**（仅 `ConversationListView` 加一个入口按钮、`ChatManager.send` 加一行就绪守卫）。

---

## 2. 文件清单（File List，相对路径）

### 2.1 新增文件

| 路径 | 作用 |
| --- | --- |
| `iPhoneAgent/Model/ModelTypes.swift` | 数据模型：`ModelCatalogItem`、`ModelFileEntry`、`DownloadState`、`DownloadProgress`、`DownloadedModel`、`DownloadHandle` 协议。 |
| `iPhoneAgent/Model/ModelCatalog.swift` | 静态模型目录 `ModelCatalog.all`（E2B/E4B 真实 HF repo + 体积 + 说明链接）。 |
| `iPhoneAgent/Model/ModelDownloadManager.swift` | `URLSessionProtocol`、`ModelDownloading`、`URLSessionModelDownloadManager`、`MockURLSession`。 |
| `iPhoneAgent/Model/ModelManager.swift` | `@MainActor ObservableObject` 单一真相源：目录 / 进度 / 已下载 / 启用态 / 持久化 / 编排下载。 |
| `iPhoneAgent/Model/ModelPersistence.swift` | `UserDefaults` 键与编解码辅助（启用态 + 已下载元数据）。 |
| `iPhoneAgent/UI/SettingsView.swift` | 设置页外壳（「本地模型」分组 + 预留关于/隐私）。 |
| `iPhoneAgent/UI/ModelCatalogView.swift` | 模型目录（可下载）+ 已下载入口。 |
| `iPhoneAgent/UI/ModelDownloadRow.swift` | 单模型行：下载按钮 / 进度条 + 取消 / 失败重试。 |
| `iPhoneAgent/UI/DownloadedModelsView.swift` | 已下载管理：占用 / 启用 / 删除 + 当前引擎展示。 |
| `iPhoneAgentTests/ModelDownloadManagerTests.swift` | 下载管理器单测（`MockURLSession`：成功/取消/重试/多分片聚合）。 |
| `iPhoneAgentTests/ModelManagerTests.swift` | `ModelManager` 状态机单测（`@MainActor`：启用/禁用/删除/持久化）。 |
| `iPhoneAgentTests/ModelCatalogTests.swift` | 目录静态数据正确性单测。 |

### 2.2 修改文件

| 路径 | 修改内容 |
| --- | --- |
| `iPhoneAgent/Model/GemmaMLXEngine.swift` | `init(weightsPath: String? = nil)`；`#if ENABLE_GEMMA_MLX` 分支 `load()`/`generate()` 使用 `self.weightsPath` 指向 `Documents/models/<modelId>/`；保留无参 `init()` 兼容既有测试。 |
| `iPhoneAgent/App/AppEnvironment.swift` | 移除 `let engine`；新增 `let modelManager: ModelManager` 与 `var currentEngine: LocalModelEngine` 计算属性；`makeManager` 注入 `currentEngine`。 |
| `iPhoneAgent/Agent/ChatManager.swift` | `send(_:)` 在 `engine.generate` 前加一行就绪守卫 `if !(await engine.isReady()) { try? await engine.load() }`（对 Mock 无副作用）。 |
| `iPhoneAgent/UI/ConversationListView.swift` | `.toolbar` 增加 `.topBarLeading` 齿轮按钮 → `SettingsView`（复用 `Theme.accent` + `gearshape`）。 |

> ⚠️ **不修改** `iPhoneAgent.xcodeproj`（TEST_HOST 已修好）、不引入 `mlx-swift` 到默认 target。

---

## 3. 数据结构与接口（Data Structures and Interfaces）

> 完整 Mermaid `classDiagram` 见 `docs/design-settings-model-download.class.mermaid`。

### 3.1 数据模型（`ModelTypes.swift`）

```swift
import Foundation

/// 单个可下载模型目录项（静态目录 / 离线优先）。
struct ModelCatalogItem: Identifiable, Sendable, Codable, Hashable {
    let id: String            // 同 <modelId> = HF repo 末段，如 "gemma-4-e4b-4bit"
    let displayName: String   // "Gemma 4 E2B"
    let repo: String          // "mlx-community/gemma-4-e2b-4bit"
    let quantization: String  // "4-bit MLX"
    let sizeBytes: Int64      // 估算总体积，用于进度总览（≈2.5GB / 3.6GB）
    let minDeviceNote: String // "手机最适配 · 2B 有效参数"
    let repoURL: URL          // HF 仓库页
    let collectionURL: URL    // 官方合集
}

/// HF 仓库内单个文件（来自 tree API 或静态兜底）。
struct ModelFileEntry: Identifiable, Sendable, Codable, Hashable {
    let id: String            // repo + "/" + path
    let path: String          // 相对仓库根路径
    let size: Int64?          // 字节；unknown 时为 nil
    let isLFS: Bool
}

/// 下载状态机。
enum DownloadState: Sendable, Equatable {
    case idle
    case fetchingList
    case downloading
    case paused
    case completed
    case failed(String)
    case cancelled
}

/// 聚合进度（跨文件）。
struct DownloadProgress: Sendable, Equatable {
    let itemID: String
    var receivedBytes: Int64
    var totalBytes: Int64     // 已确知用真实总和，否则回退 catalog.sizeBytes
    var fileIndex: Int
    var fileCount: Int
    var state: DownloadState
    var speedBytesPerSec: Double
    var errorMessage: String?
    var fraction: Double { totalBytes > 0 ? min(1, Double(receivedBytes) / Double(totalBytes)) : 0 }
}

/// 已下载模型元数据（持久化）。
struct DownloadedModel: Identifiable, Sendable, Codable, Hashable {
    let id: String            // = catalog item id
    let catalogItemID: String
    let directoryName: String // 沙盒目录名（<modelId>）
    let sizeBytes: Int64      // 实际磁盘占用
    let downloadedAt: Date
    var isEnabled: Bool
    var loadError: String?
}

/// 下载任务句柄（取消 / 恢复），由管理器在 @MainActor 实现。
@MainActor protocol DownloadHandle {
    func cancel()
    func resume()
}
```

### 3.2 下载管理器接口（`ModelDownloadManager.swift`）

```swift
import Foundation

/// 可测试网络会话 seam：URLSession 通过 extension 直接遵循；测试注入 MockURLSession。
protocol URLSessionProtocol: Sendable {
    func data(from url: URL) async throws -> (Data, URLResponse)              // HF tree API
    func downloadTask(with url: URL, delegate: URLSessionDownloadDelegate) -> URLSessionDownloadTask
    func downloadTask(withResumeData data: Data, delegate: URLSessionDownloadDelegate) -> URLSessionDownloadTask
}
extension URLSession: URLSessionProtocol {}

/// 下载管理器公共接口（视图模型单测可注入 Mock 实现）。
@MainActor protocol ModelDownloading {
    /// 拉取仓库文件清单；网络失败由调用方回退到静态清单。
    func fetchFileList(repo: String, branch: String) async throws -> [ModelFileEntry]
    /// 将目录项全部文件下载到 destinationDir，回调聚合进度 / 完成；返回 DownloadHandle 供取消/恢复。
    func download(item: ModelCatalogItem,
                  files: [ModelFileEntry],
                  destinationDir: URL,
                  onProgress: @escaping (DownloadProgress) -> Void,
                  onCompletion: @escaping (Result<Void, Error>) -> Void) -> DownloadHandle
}

/// 基于 URLSession 的真实实现（不 import mlx-swift）。
@MainActor final class URLSessionModelDownloadManager: ModelDownloading {
    static let shared = URLSessionModelDownloadManager()
    private let session: URLSessionProtocol
    private var tasks: [String: DownloadContext] = [:]   // keyed by catalog item id
    init(session: URLSessionProtocol = URLSession.shared) { self.session = session }
    // 内部：URLSessionDownloadDelegate 聚合每文件 bytesReceived；
    //      目录创建用 FileManager；失败用 resumeData 续传；onProgress 仅主线程回调。
}

/// 测试中注入：按预置返回数据 / 模拟进度 / 注入错误，覆盖成功/取消/重试/聚合。
final class MockURLSession: URLSessionProtocol { /* 预置 data + 可控失败 */ }
```

### 3.3 静态目录（`ModelCatalog.swift`）

```swift
import Foundation

enum ModelCatalog {
    static let collectionURL = URL(string: "https://huggingface.co/collections/google/gemma-4")!
    static let all: [ModelCatalogItem] = [e2b, e4b]

    static let e2b = ModelCatalogItem(
        id: "gemma-4-e2b-4bit",
        displayName: "Gemma 4 E2B",
        repo: "mlx-community/gemma-4-e2b-4bit",
        quantization: "4-bit MLX",
        sizeBytes: 2_500_000_000,
        minDeviceNote: "手机最适配 · 2B 有效参数",
        repoURL: URL(string: "https://huggingface.co/mlx-community/gemma-4-e2b-4bit")!,
        collectionURL: collectionURL
    )
    static let e4b = ModelCatalogItem(
        id: "gemma-4-e4b-4bit",
        displayName: "Gemma 4 E4B",
        repo: "mlx-community/gemma-4-e4b-4bit",
        quantization: "4-bit MLX",
        sizeBytes: 3_600_000_000,
        minDeviceNote: "需较新机型 · 4B 有效参数",
        repoURL: URL(string: "https://huggingface.co/mlx-community/gemma-4-e4b-4bit")!,
        collectionURL: collectionURL
    )

    /// 由 HF repo 推导 <modelId> 沙盒目录名（last path component）。
    static func modelID(for repo: String) -> String {
        repo.components(separatedBy: "/").last ?? repo
    }
}
```

### 3.4 模型状态真相源（`ModelManager.swift`）

```swift
import Foundation

@MainActor final class ModelManager: ObservableObject {
    static let shared = ModelManager()

    @Published private(set) var catalog: [ModelCatalogItem] = ModelCatalog.all
    @Published private(set) var progress: [String: DownloadProgress] = [:]
    @Published private(set) var downloaded: [DownloadedModel] = []
    @Published private(set) var enabledModelID: String?
    @Published private(set) var engineDisplayName: String = MockModelEngine().displayName
    @Published var notice: String?          // 默认构建下启用时的提示

    let downloader: ModelDownloading        // 可注入（单测用 Mock）

    init(downloader: ModelDownloading = URLSessionModelDownloadManager.shared) {
        self.downloader = downloader
        self.loadPersisted()
        self.refreshDownloaded()
        self.syncEngineLabel()
    }

    // MARK: 下载编排
    func startDownload(_ item: ModelCatalogItem)
    func cancelDownload(_ id: String)
    func retryDownload(_ id: String)

    // MARK: 文件 / 目录
    func destinationDir(for id: String) -> URL          // Documents/models/<id>/
    func isDownloaded(_ id: String) -> Bool
    func sizeOnDisk(_ id: String) -> Int64
    func weightsPath(for id: String) -> String?         // 已下载返回绝对目录路径，否则 nil

    // MARK: 启用 / 禁用
    func enable(_ id: String) throws                   // 预检文件存在后提交；失败抛 AgentError
    func disable(_ id: String)

    // MARK: 删除
    func delete(_ id: String) throws                   // 删目录 + 元数据；若启用则先 disable

    // MARK: 持久化
    private func loadPersisted()
    private func persistEnabled()
    private func persistDownloaded()
    private func syncEngineLabel()
}
```

### 3.5 `GemmaMLXEngine` 改造（`GemmaMLXEngine.swift`）

```swift
struct GemmaMLXEngine: LocalModelEngine {
    let id = "gemma-mlx"
    let displayName = "Gemma（MLX 本地）"
    private let weightsPath: String?

    /// weightsPath 为沙盒内模型目录绝对路径；nil 时沿用默认候选（兼容既有测试 GemmaMLXEngine()）。
    init(weightsPath: String? = nil) { self.weightsPath = weightsPath }

    #if ENABLE_GEMMA_MLX
    private var model: Any? = nil
    func isReady() async -> Bool { model != nil }
    func load() async throws {
        let dir = weightsPath ?? defaultCandidates().first?.path
        guard let d = dir, FileManager.default.fileExists(atPath: d) else {
            throw AgentError.modelLoadFailed("未找到 Gemma 权重目录：\(weightsPath ?? "默认候选")")
        }
        // model = try await MLXLLM.load(URL(fileURLWithPath: d))  // 真实加载待补全
        throw AgentError.modelLoadFailed("ENABLE_GEMMA_MLX=YES 下需补全 MLX 加载调用")
    }
    func generate(messages: [ModelMessage], config: ModelConfig) -> AsyncThrowingStream<ModelChunk, Error> {
        // 用 self.weightsPath 目录加载/推理（真实路径待补全）
    }
    #else
    func isReady() async -> Bool { false }
    func load() async throws {
        throw AgentError.engineUnavailable("Gemma 本地引擎未启用（ENABLE_GEMMA_MLX=NO）。当前使用 Mock 引擎。")
    }
    func generate(messages: [ModelMessage], config: ModelConfig) -> AsyncThrowingStream<ModelChunk, Error> {
        AsyncThrowingStream { $0.finish(throwing: AgentError.engineUnavailable("…ENABLE_GEMMA_MLX=NO…")) }
    }
    #endif
}
```

> 保留 `init()` 无参（默认 `weightsPath=nil`）→ `ModelEngineTests.testGemmaStubThrowsWhenDisabled` 现有测试**继续全绿**。

### 3.6 `AppEnvironment` 改造（`AppEnvironment.swift`）

```swift
@MainActor final class AppEnvironment {
    static let shared = AppEnvironment()

    let modelManager: ModelManager                 // 新增

    /// 计算属性：运行时引擎切换的唯一出口。
    var currentEngine: LocalModelEngine {
        #if ENABLE_GEMMA_MLX
        if let id = modelManager.enabledModelID,
           let path = modelManager.weightsPath(for: id) {
            return GemmaMLXEngine(weightsPath: path)
        }
        #endif
        return MockModelEngine()
    }
    @available(*, deprecated, message: "用 currentEngine")   // 兼容别名（无外部引用可删）
    var engine: LocalModelEngine { currentEngine }

    let health: HealthServicing
    // ... 其余服务不变 ...

    private init() {
        self.modelManager = ModelManager()          // 替换原 engine 选择
        self.health = HealthService(); /* ... */
    }

    private func makeManager(conversation: Conversation) -> ChatManager {
        let session = AgentSession(conversation: conversation)
        let cm = ChatManager(session: session, engine: currentEngine,   // 注入 currentEngine
                             toolDispatcher: dispatcher, store: store)
        session.chatManager = cm
        managers[conversation.id] = cm
        return cm
    }
}
```

### 3.7 `ChatManager` 最小改造（`ChatManager.swift`）

在 `send(_:)` 的 `for try await chunk in engine.generate(...)` **之前**插入一行就绪守卫：

```swift
// 保证引擎就绪（Mock 的 isReady 恒 true → load 不会被调用，无副作用）
if !(await engine.isReady()) {
    try? await engine.load()
}
for try await chunk in engine.generate(messages: modelMessages, config: ModelConfig()) { /* ... */ }
```

> 既有对话持有的 `engine`(let) 不变；此守卫对 Mock 无影响，仅使 Gemma 路径（`ENABLE_GEMMA_MLX=YES`）在生成前完成加载。

---

## 4. `#if ENABLE_GEMMA_MLX` 守卫位置（合规关键）

| 文件 | 守卫范围 | 说明 |
| --- | --- | --- |
| `iPhoneAgent/Model/GemmaMLXEngine.swift` | 整个真实 MLX 分支（`#if` / `#else` / `#endif`） | 守卫 `load()` / `generate()` / `isReady()`；默认编译为抛 `engineUnavailable` 的桩。 |
| `iPhoneAgent/App/AppEnvironment.swift` | `currentEngine` 计算属性内 | 仅当宏开启且已启用+已下载才返回 `GemmaMLXEngine(weightsPath:)`，否则 `MockModelEngine()`。 |
| 下载管理器 / `ModelCatalog` / `ModelManager` / `ModelPersistence` / 全部 UI | **无守卫，永不 import mlx-swift** | 默认构建即可编译/测试，不拉取 SPM 依赖。 |

> 验收：`xcodebuild build` / `xcodebuild test`（模拟器，默认宏关闭）通过且**不触发 `mlx-swift` 下载**。

---

## 5. 程序调用流程（Sequence Diagrams）

> 完整 Mermaid 见 `docs/design-settings-model-download.sequence.mermaid`。

### 5.1 进入设置 → 目录 → 触发下载

```mermaid
sequenceDiagram
    autonumber
    actor U as 用户
    participant CL as ConversationListView
    participant SV as SettingsView
    participant CV as ModelCatalogView
    participant MM as ModelManager(@MainActor)
    participant DM as URLSessionModelDownloadManager
    participant FS as FileManager/Documents

    U->>CL: 点齿轮(.topBarLeading)
    CL->>SV: navigationDestination(SettingsView)
    U->>SV: 点「本地模型」
    SV->>CV: NavigationLink(ModelCatalogView)
    U->>CV: 点某模型 [下载]
    CV->>MM: startDownload(item)
    MM->>MM: progress[item.id]=fetchingList
    MM->>DM: fetchFileList(repo, "main")
    DM-->>MM: [ModelFileEntry]
    MM->>MM: progress=downloading(聚合)
    loop 每个文件
        MM->>DM: download(item, files, dir, onProgress, onCompletion)
        DM->>FS: 创建 Documents/models/<id>/<file>
        DM-->>MM: onProgress(DownloadProgress)
        MM->>MM: @Published progress 更新
        MM-->>CV: 进度条刷新
    end
    DM-->>MM: onCompletion(.success)
    MM->>MM: 写入 DownloadedModel + persistDownloaded()
    MM-->>CV: 状态→已下载
```

### 5.2 启用模型 → 新建对话使用 Gemma

```mermaid
sequenceDiagram
    autonumber
    actor U as 用户
    participant DMV as DownloadedModelsView
    participant MM as ModelManager
    participant AE as AppEnvironment
    participant CM as ChatManager
    participant GE as GemmaMLXEngine

    U->>DMV: 点 [启用]
    DMV->>MM: enable(id)
    MM->>MM: 预检文件存在 → enabledModelID=id; persistEnabled()
    MM->>MM: syncEngineLabel()="Gemma（MLX 本地）"
    U->>DMV: 返回并新建对话
    DMV->>AE: managerForNew()
    AE->>AE: currentEngine → GemmaMLXEngine(weightsPath:)
    AE->>CM: ChatManager(engine: Gemma)
    U->>CM: send("分析…")
    CM->>CM: isReady()? false → try? load()
    CM->>GE: load() / generate()
    GE-->>CM: ModelChunk 流
    CM-->>U: 显示本地推理结论
```

### 5.3 默认构建（`ENABLE_GEMMA_MLX=NO`）下启用 → 优雅降级

```mermaid
sequenceDiagram
    autonumber
    actor U as 用户
    participant DMV as DownloadedModelsView
    participant MM as ModelManager
    participant AE as AppEnvironment
    participant CM as ChatManager
    participant ME as MockModelEngine

    U->>DMV: 点 [启用]（默认构建）
    DMV->>MM: enable(id)
    MM->>MM: enabledModelID=id; notice="需在 Xcode 开启 ENABLE_GEMMA_MLX 才能真实本地推理"
    U->>AE: managerForNew()
    AE->>AE: currentEngine (#else 分支) → MockModelEngine()
    AE->>CM: ChatManager(engine: Mock)
    CM->>ME: generate(...)
    ME-->>CM: 确定性流式文本（不崩）
    CM-->>U: 显示 Mock 结论 + 提示
```

### 5.4 删除「已启用」模型 → 回退 Mock

```mermaid
sequenceDiagram
    autonumber
    actor U as 用户
    participant DMV as DownloadedModelsView
    participant MM as ModelManager
    participant FS as FileManager

    U->>DMV: 点 [删除]（该项为当前启用）
    DMV->>MM: delete(id)
    MM->>MM: disable(id) → enabledModelID=nil; persistEnabled()
    MM->>FS: 移除 Documents/models/<id>/
    MM->>MM: 移除 DownloadedModel; persistDownloaded()
    Note over MM,CM: 新对话 AE.currentEngine → MockModelEngine()；<br/>已打开且持 Gemma 引擎的旧 ChatManager 在 generate 时抛错，<br/>由 ChatManager.send 的 catch 展示提示（不崩）。
```

---

## 6. 三个关键设计决策（最终方案）

### 决策 1 · 引擎运行时切换机制 → **采用 ModelManager + currentEngine（构造时注入）**

- **方案选定**：`ModelManager` 作为模型状态单一真相源；`AppEnvironment.currentEngine` 为计算属性；`ChatManager` 在**构造时**通过 `makeManager` 注入 `currentEngine`。
- **既有对话零侵入**：已存在的 `ChatManager` 以 `let` 持有其创建时的引擎引用，不会被替换；仅**新** `ChatManager`（新建对话 / 重新打开）按当前 `currentEngine` 获得 Gemma 或 Mock。
- **`ChatManager.send` 加一行就绪守卫**（`if !(await engine.isReady()) { try? await engine.load() }`）：对 Mock 无副作用，使 Gemma 路径在生成前完成加载。
- **回退 HybridEngine 包裹器**：曾考虑 `HybridEngine` 在 `generate` 时动态转发 Gemma/Mock，可让旧对话也热切换；但因引擎为值类型 + `Sendable` + `ObservableObject` 引用持有存在摩擦，且 PRD 明确要求「既有对话不受影响」，故**本期不选**，留作后续（见 §10）。
- **currentEngine 逻辑**：`#if ENABLE_GEMMA_MLX` 开启 且 `enabledModelID` 已下载 → `GemmaMLXEngine(weightsPath:)`；否则 `MockModelEngine()`。

### 决策 2 · 沙盒目录 → `Documents/models/<modelId>/`

- `<modelId>` = HF repo **末段路径组件**（经 `ModelCatalog.modelID(for:)` 推导）。示例：`mlx-community/gemma-4-e4b-4bit` → 目录名 `gemma-4-e4b-4bit`。
- 下载落盘：`Documents/models/<modelId>/`（含全部权重分片 + tokenizer + config.json）。
- `GemmaMLXEngine.init(weightsPath:)` 接收该目录绝对路径；`#if ENABLE_GEMMA_MLX` 的 `load()` 用 `self.weightsPath` 加载。
- 与默认 Mock 路径解耦，避免误加载。

### 决策 3 · 启用态持久化 + 默认构建行为

- **持久化**：`UserDefaults` 存 `enabledModelID` 与已下载元数据数组（JSON）；`ModelManager.init` 启动时 `loadPersisted()` + `refreshDownloaded()` 恢复。
- **默认构建（`ENABLE_GEMMA_MLX=NO`）**：用户仍可下载、标记启用；但 `currentEngine` 永远返回 `MockModelEngine()`，UI 通过 `ModelManager.notice` 显示「需在 Xcode 中开启 ENABLE_GEMMA_MLX 才能真实本地推理」——**优雅降级，不崩**。
- **真实推理**：仅在用户经 SPM 添加 `mlx-swift` + 定义 `-D ENABLE_GEMMA_MLX` 后生效（真机验证）。

---

## 7. 共享约定（Shared Knowledge，给工程师）

- 所有网络/引擎错误统一走 `AgentError`（`engineUnavailable` / `modelLoadFailed` / `modelNotReady` / `invalidArgument`），UI 捕获转友好提示。
- UI 一律 `ObservableObject` + `@Published` + `@MainActor`；**禁止 `@Observable` 宏**（Xcode 26 会崩）。
- 单元测试辅助/方法标注 `@MainActor`；新增测试不得破坏现有 26 个测试。
- 沙盒模型根：`FileManager.default.urls(for: .documentDirectory)[0].appendingPathComponent("models")`。
- 进度总览：当 HF tree `size` 未知时，`DownloadProgress.totalBytes` 回退 `catalogItem.sizeBytes`。
- `UserDefaults` 键：`com.iphoneagent.model.enabledID`（String?）、`com.iphoneagent.model.downloaded`（Data，JSON `[DownloadedModel]`）。
- 所有新增 Swift 文件默认 `import Foundation`，**不得 `import MLXLLM` / `import mlx_swift`**（除 `GemmaMLXEngine` 的 `#if` 分支，且默认不编译）。
- 入口按钮样式：复用 `Theme.accent` + `Image(systemName: "gearshape")`，与 `.topBarTrailing` 新建按钮对称。

---

## 8. 依赖包说明（Required Packages）

| 包 | 版本 / 来源 | 用途 | 是否默认构建引入 |
| --- | --- | --- | --- |
| （无第三方依赖） | — | 下载/状态/UI 全部基于 `Foundation` + `SwiftUI` | 是（无需新增） |
| `mlx-swift` | SPM `github.com/ml-explore/mlx-swift` | 真实 Gemma 本地推理 | **否**；仅 `ENABLE_GEMMA_MLX=YES` 时由开发者手动添加，默认构建不拉取 |

> 默认（模拟器/CI）构建不产生任何新 SPM 下载；`xcodebuild test` 全绿。

---

## 9. 有序任务列表（Task Decomposition，≤5 个，按依赖）

> 说明：本工程为**既有 Xcode 项目**（非 greenfield），`pbxproj` 按约束不修改，故「项目基础设施」任务适配为**数据/引擎基础层（T01）**，它是后续所有任务的前置。每个任务 ≥3 个文件。

### T01 · 数据层与下载引擎基础（Model 层） — P0
- **依赖**：无
- **源文件**：`iPhoneAgent/Model/ModelTypes.swift`、`iPhoneAgent/Model/ModelCatalog.swift`、`iPhoneAgent/Model/ModelDownloadManager.swift`、`iPhoneAgent/Model/GemmaMLXEngine.swift`
- **内容**：定义 `ModelCatalogItem`/`ModelFileEntry`/`DownloadState`/`DownloadProgress`/`DownloadedModel`/`DownloadHandle`；`ModelCatalog.all`（E2B/E4B 真实 HF repo）；`URLSessionProtocol` + `ModelDownloading` + `URLSessionModelDownloadManager` + `MockURLSession`；改造 `GemmaMLXEngine.init(weightsPath:)` 与 `#if` 分支（保留无参 `init()`）。

### T02 · 模型状态真相源 ModelManager + 持久化 + DI — P0
- **依赖**：T01
- **源文件**：`iPhoneAgent/Model/ModelManager.swift`、`iPhoneAgent/Model/ModelPersistence.swift`、`iPhoneAgent/App/AppEnvironment.swift`
- **内容**：实现 `ModelManager`（目录/进度/已下载/启用态/编排下载/删除）；`ModelPersistence`（UserDefaults 键与编解码）；改造 `AppEnvironment`（新增 `modelManager` + `currentEngine` 计算属性 + `makeManager` 注入 `currentEngine`）。

### T03 · 入口导航 + 引擎就绪守卫 — P0
- **依赖**：T02
- **源文件**：`iPhoneAgent/UI/ConversationListView.swift`、`iPhoneAgent/UI/SettingsView.swift`、`iPhoneAgent/Agent/ChatManager.swift`
- **内容**：`ConversationListView` 增加 `.topBarLeading` 齿轮 → `SettingsView`；新建 `SettingsView` 外壳（「本地模型」分组 + 预留关于/隐私）；`ChatManager.send` 增加就绪守卫 `if !(await engine.isReady()) { try? await engine.load() }`。

### T04 · 设置子页 UI（目录 / 进度 / 已下载管理） — P0
- **依赖**：T02（T03 仅提供导航入口）
- **源文件**：`iPhoneAgent/UI/ModelCatalogView.swift`、`iPhoneAgent/UI/ModelDownloadRow.swift`、`iPhoneAgent/UI/DownloadedModelsView.swift`
- **内容**：模型目录列表（可下载 + 已下载入口）、单模型下载行（进度条/取消/重试）、已下载管理（占用/启用/删除 + 当前引擎展示）；均 `@StateObject var model = AppEnvironment.shared.modelManager` 绑定 `@Published`。

### T05 · 单元测试 + 全绿验证 — P0
- **依赖**：T01、T02、T04
- **源文件**：`iPhoneAgentTests/ModelDownloadManagerTests.swift`、`iPhoneAgentTests/ModelManagerTests.swift`、`iPhoneAgentTests/ModelCatalogTests.swift`
- **内容**：`MockURLSession` 单测覆盖下载成功/取消/重试/多分片聚合；`ModelManager` 状态机单测（`@MainActor`：启用/禁用/删除/持久化恢复）；`ModelCatalog` 静态数据正确性；运行 `xcodebuild test` 确认现有 26 + 新增全绿。

### 任务依赖图

```mermaid
graph TD
    T01[T01 数据/下载基础] --> T02[T02 ModelManager+持久化+DI]
    T02 --> T03[T03 入口+守卫]
    T02 --> T04[T04 设置子页 UI]
    T03 --> T04
    T01 --> T05[T05 单元测试+全绿]
    T02 --> T05
    T04 --> T05
```

---

## 10. 待明确事项（Anything UNCLEAR / Open Questions）

1. **真实 MLX 加载/推理代码**：`#if ENABLE_GEMMA_MLX` 分支内仅留桩与守卫；真实 `MLXLLM.load` / `generate` 调用需在 `ENABLE_GEMMA_MLX=YES` 真机构建中补全（超出本设计范围，记录为后续任务）。
2. **HF tree API `size` 字段**：4-bit 仓库是否返回真实分片大小未知；进度总览在两可时回退 `catalog.sizeBytes`，UI 以估算值展示。
3. **并发 / 断点续传粒度（P1-2）**：MVP 建议**串行下载分片 + `resumeData` 续传**；多分片并发作为后续增强（接口已预留 `files` 数组，便于后续并行）。
4. **已打开旧对话的引擎回退**：删除「已启用」模型后，新对话回退 Mock；**已打开且持有 Gemma 引擎引用的旧 `ChatManager`** 因引擎为值类型保持引用，`generate` 会抛错并由 `ChatManager.send` 的 catch 展示提示（不崩）。若要求旧对话也即时回退，需引入 `HybridEngine`（后续，见决策 1）。
5. **后台下载（OQ8）**：MVP 不做 App 退后台继续下载，记录为后续。
6. **速度与 ETA（P2-3）**：`DownloadProgress` 已含 `speedBytesPerSec` 字段，UI 是否展示可选；默认可暂不选。
7. **验证环境**：模拟器默认构建全绿为门禁；`ENABLE_GEMMA_MLX=YES` 真实推理仅真机验证，本设计不保证该路径在无权重时通过。
8. **`ModelManager` 与 `AppEnvironment` 单例关系**：两者均为 `shared` 单例；`AppEnvironment.modelManager` 持有 `ModelManager.shared`（同一实例），UI 用 `AppEnvironment.shared.modelManager` 取，保证状态一致。

---

## 11. 验收对照（与 PRD 门禁）

| PRD 验收 | 设计覆盖 |
| --- | --- |
| 模拟器默认构建 `build`/`test` 全绿且不拉 `mlx-swift` | §4 守卫范围 + §8 依赖说明 |
| 设置入口可见、目录显示 E2B/E4B 及体积/适配说明 | T03 + T04 + `ModelCatalog` |
| 触发下载进度 0%→100%，可取消无残留，失败可重试 | T01 `ModelDownloading` + T04 `ModelDownloadRow` |
| 删除已下载模型后目录清除、占用归零、启用撤销 | T02 `delete()` + §5.4 |
| 启用后新对话走 Gemma（`ENABLE=YES` 真机）；默认/未启用走 Mock，既有对话正常 | 决策 1 + §5.2/§5.3 |
| `ModelDownloadManager` Mock `URLSession` 单测覆盖成功/取消/重试/聚合 | T01 + T05 |

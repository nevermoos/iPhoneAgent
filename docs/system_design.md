# iPhoneAgent —— 分层架构设计 + 任务分解（设计文档 v1）

> 作者：高见远（架构师） · 面向工程师的可直接落地的设计
> 目标平台：iPhone / iOS 17.0+ · 语言：Swift 5.9 · UI：SwiftUI
> 关联任务：团队任务看板 #1（本设计） → #2~#7（实现） → #8（文档+提交推送）

---

## 0. 文档说明与总览

本文件只做**架构设计与任务分解**，不包含实现代码（但所有接口签名具体到工程师可照写）。
设计严格遵循团队已确认决策：

- 四层 + Siri 意图层；单 App Target；手写 `project.pbxproj`。
- 模型层为**可插拔协议** `LocalModelEngine`，提供两类真实端侧引擎：**`AppleOnDeviceEngine`**（iOS 26+ Apple Foundation Models，零权重）与 **`GemmaMLXEngine`**（MLX 本地权重，4-bit 量化）；**不提供演示 / Mock 引擎**——未配置任何可用引擎时由 `AppEnvironment` 解析为 `NoopEngine`（直接抛错并给出引导），绝不返回伪造数据。
- 工具调用（健康/照片/位置）由**业务逻辑层编排**（`IntentParser` + `ToolDispatcher` + `Tools`），不依赖模型原生 function-calling —— 这样逻辑确定性、可测试、可脱离设备框架跑通核心逻辑。
- 工程**开箱可编译、可真机运行**：MLX 推理内核以 SPM 包（`ml-explore/mlx-swift-lm`、`huggingface/swift-transformers`）写入 `project.pbxproj`，运行时以 `canImport(MLXLLM)` / `isMLXLinked` 判定是否链接；未链接时 `GemmaMLXEngine` 退化为抛错桩；Apple 端侧引擎以 `canImport(FoundationModels)` 条件编译，旧 SDK 下整文件排除。测试 target 通过协议把 Services Mock 掉。

配套图文件：
- 类图：`docs/class-diagram.mermaid`
- 时序图：`docs/sequence-diagram.mermaid`

---

## 1. 实现方案 + 框架选型

### 1.1 分层职责

| 层 | 目录 | 职责 | 是否依赖设备框架 |
|---|---|---|---|
| 网络/模型层 | `Model/` | 文本生成抽象与实现；Mock / Gemma(MLX) / 可选远程回退 | 否（Gemma 真机才加载权重） |
| 数据服务层 | `Services/` | 封装 HealthKit / PhotoKit / Vision / CoreLocation，暴露纯 Swift `async` 接口；权限申请；位置逆地理编码 | 是（仅真机/模拟器有数据） |
| 业务逻辑层 | `Agent/` | 会话模型、意图解析、工具分发、对话编排、持久化 | 否（可 Mock 服务） |
| UI 层 | `UI/` | SwiftUI 聊天界面、会话列表、消息气泡、工具中间态、输入框 | 否 |
| Siri 意图层 | `Intents/` | AppIntents 暴露给 Siri/Shortcuts，桥接到 `ChatManager` | 否 |

### 1.2 框架选型与理由

- **SwiftUI + Observation（`@Observable`，iOS 17 新宏）**：声明式、与 `@MainActor` 协作顺滑；部署目标 17.0 因此可直接用 `@Observable`（无需 `ObservableObject` 样板）。
- **AppIntents（系统框架）**：iOS 17 在主 target 即可注册 Shortcuts/Siri；参考 OpenMinis 的 `AskMinisIntent` + `MinisShortcutsProvider` 模式。
- **async/await + `AsyncThrowingStream`**：模型流式输出、工具状态流式回报都用 stream，UI 逐字渲染、逐条展示“正在读取…”。
- **MLX Swift（`MLXLLM` / `MLX`，可选 SPM）**：本地跑 Gemma。默认**不加入工程**，用 `#if ENABLE_GEMMA_MLX` 守卫真实实现，未开启时 `GemmaMLXEngine` 编译为**抛出 `engineUnavailable` 的桩**，保证开箱编译。
- **HealthKit / PhotoKit / Vision（系统框架）**：直接调用，封装为 `Servicing` 协议以便测试注入替身。
- **XCTest（测试 target 自带）**：对引擎、Service（Mock）、工具、ChatManager、意图做单元/集成测试。

### 1.3 各层关键技术点

- **模型层**：统一 `ModelMessage`（role+content+可选 tool 回填）、`ModelChunk`（流式文本/完成）、`ModelConfig`（maxTokens、temperature、weightsPath）。引擎协议返回 `AsyncThrowingStream<ModelChunk, Error>`。
- **服务层**：所有方法 `async throws`；`HKHealthStore` 单例复用；步数用 `HKStatisticsCollectionQuery` 按天聚合，心率用 `HKSampleQuery` 取样本；照片用 `PHAsset.fetchAssets(with:)` + `creationDate` 过滤、`PHImageManager.requestImageDataAndOrientation` 取 JPEG；Vision 用 `VNImageRequestHandler` + `VNClassifyImageRequest` / `VNRecognizeTextRequest`。**把 `VNClassificationObservation` 包装为 `SceneClassification`（Sendable）**，避免跨隔离域类型问题。
- **业务层**：`IntentParser` 规则解析自然语言 → `AgentIntent`；`ToolDispatcher` 路由到 `HealthTool`/`PhotoTool`；工具以 `AsyncThrowingStream<ToolEvent>` 回报 `.status`(中间态)/`.result`(结构化数据)；`ChatManager` 把工具结果回填为 `tool` 角色消息，再调 `LocalModelEngine.generate` 生成自然语言结论；`ConversationStore` 用 JSON + `FileManager` 持久化。
- **UI 层**：`NavigationStack` + `List` 会话列表 → `ChatView` 详情；消息气泡、工具中间态（带 spinner）、底部输入栏；`@Observable` 的 `ChatManager` 持有 UI 状态（`messages/isProcessing/toolStatus`）。
- **意图层**：`AskAgentIntent`（`openAppWhenRun=true`）→ 通过 `AppEnvironment` 取/建 `ChatManager` → `send(prompt)`；`NewChatIntent`/`AnalyzeHealthIntent`/`FindPhotoIntent` 复用同一管线。

---

## 1.4 三大子系统与首屏入口（iPhoneAgent / Photo / Relateo）

工程已整合为三大子系统，统一由 `RootTabView`（首屏底部 Tab 栏）承载，三个 Tab：

| Tab | 子系统 | 入口 / 主视图 | DI 容器 | 视觉 |
|---|---|---|---|---|
| 聊天 | 端侧 AI 对话（原 Agent/UI/Model/Services/Intents） | `ContentView` → `ConversationListView` → `ChatView` | `AppEnvironment`（单例，持有 ModelManager / Services / ToolDispatcher / ConversationStore） | 浅色（Theme） |
| 相册 | 本地照片智能整理（原 PhotoManager 迁移） | `AlbumListView` 及其子页 | `AppContainer`（SwiftData `PersistenceController` + 仓储 + `AnalysisPipeline` + `AnalysisScheduler`） | 暗色（PMColor） |
| 人脉设置 | 本地人脉关系库（原 relateo 迁移） | `PersonLibraryView`（主页）+ `SettingsView`（齿轮进入） | `RelateoEnvironment`（SwiftData `ModelContainer` + 本地服务单例） | 浅色（Relateo Tokens） |

- **首屏即 Tab**：`iPhoneAgentApp` 的 `WindowGroup` 直接挂 `RootTabView`；默认停在「聊天」Tab。
- **人脉库路由**：人脉设置 Tab 用单一 `NavigationStack` + `Route` 枚举（在 `RootTabView.destination(for:)` 统一注册），人脉库主页与所有子页（详情 / 编辑 / 添加 / 图谱 / 设置）走同一条栈。
- **设置入口收敛**：设置页（`SettingsView`）不再作为独立 Tab，改由人脉库顶栏齿轮（`Route.settings`）进入；「聊天」Tab 的会话列表仍保留一个齿轮作为兜底入口。
- **后台分析**：相册端侧分析在 `iPhoneAgentApp.init` 注册 `BGProcessingTask`，进入后台后断点续算 / 每日增量。

> 详细交互见 `docs/interaction-design.md`；产品定义见 `docs/prd.md`。

## 2. 文件列表及相对路径（含所属层）

> 根：`/Users/chenmo/work/newProject/iPhoneAgent/`
> 工程文件手写 `project.pbxproj`（含主 target `iPhoneAgent` + 测试 target `iPhoneAgentTests`）。

### 工程/配置
| 文件 | 层 | 说明 |
|---|---|---|
| `iPhoneAgent.xcodeproj/project.pbxproj` | 工程 | 手写工程：主/测试 target、build settings、文件引用、Compile Sources/Resources 阶段、条件编译 `ENABLE_GEMMA_MLX` |
| `iPhoneAgent/Resources/Info.plist` | 配置 | 隐私描述：NSHealthShareUsageDescription、NSPhotoLibraryUsageDescription、NSPhotoLibraryAddUsageDescription 等 |
| `iPhoneAgent/Resources/iPhoneAgent.entitlements` | 配置 | HealthKit、photo library 能力；可选 application-groups |
| `iPhoneAgent/Resources/Assets.xcassets` | 资源 | 图标/颜色集（AppIcon、AccentColor） |

### 入口与依赖装配（跨层）
| 文件 | 层 | 说明 |
|---|---|---|
| `iPhoneAgent/iPhoneAgentApp.swift` | 入口 | `@main` App，装配 `AppEnvironment`，根视图 `ContentView` |
| `iPhoneAgent/App/AppEnvironment.swift` | DI | 单例装配全部依赖；选择 `modelEngine`（Mock/Gemma）；`makeChatManager(...)` 工厂 |
| `iPhoneAgent/UI/Theme.swift` | UI | 颜色/字体/间距常量 |

### 网络/模型层 `Model/`
| 文件 | 层 | 说明 |
|---|---|---|
| `iPhoneAgent/Model/LocalModelEngine.swift` | 模型 | 协议 `LocalModelEngine` + `ModelMessage`/`ModelChunk`/`ModelConfig`/`ModelRole` |
| `iPhoneAgent/Model/MockModelEngine.swift` | 模型 | 确定性回退引擎，按工具回填数据生成结论，逐词流式 |
| `iPhoneAgent/Model/GemmaMLXEngine.swift` | 模型 | `#if ENABLE_GEMMA_MLX` 真实 MLX 实现；否则桩（抛 `engineUnavailable`） |
| `iPhoneAgent/Model/RemoteAPIClient.swift` | 模型 | 可选远程回退（默认关闭），连接池/超时管理思路 |

### 数据服务层 `Services/`
| 文件 | 层 | 说明 |
|---|---|---|
| `iPhoneAgent/Services/Permissions.swift` | 服务 | 统一申请 HealthKit / PhotoKit 授权（`async throws`） |
| `iPhoneAgent/Services/HealthService.swift` | 服务 | `HealthServicing` 协议 + `HealthService` 实现（步数/心率） |
| `iPhoneAgent/Services/PhotoService.swift` | 服务 | `PhotoServicing` 协议 + `PhotoService` 实现（检索/导出） |
| `iPhoneAgent/Services/VisionService.swift` | 服务 | `VisionServicing` 协议 + `VisionService` 实现（分类/OCR） |

### 业务逻辑层 `Agent/`
| 文件 | 层 | 说明 |
|---|---|---|
| `iPhoneAgent/Agent/Message.swift` | 业务 | `Message`（可持久化）、`ChatMessage`（UI 用，含 transient）、`ToolCallInfo` |
| `iPhoneAgent/Agent/AgentSession.swift` | 业务 | 活动会话封装（Conversation + ChatManager 引用） |
| `iPhoneAgent/Agent/ConversationStore.swift` | 业务 | JSON + FileManager 持久化/读取会话 |
| `iPhoneAgent/Agent/IntentParser.swift` | 业务 | 自然语言 → `AgentIntent`（规则、确定性） |
| `iPhoneAgent/Agent/AgentIntent.swift` | 业务 | `AgentIntent` / `HealthMetric` / `DateSpec` 模型 |
| `iPhoneAgent/Agent/ToolDispatcher.swift` | 业务 | `AgentTool` 协议 + `ToolDispatcher` 路由 + `ToolEvent`/`ToolResult` |
| `iPhoneAgent/Agent/Tools/HealthTool.swift` | 业务 | 健康工具：调 `HealthService` → `ToolResult` |
| `iPhoneAgent/Agent/Tools/PhotoTool.swift` | 业务 | 照片工具：调 `PhotoService`+`VisionService` → `ToolResult` |
| `iPhoneAgent/Agent/ChatManager.swift` | 业务 | `@MainActor @Observable` 编排：send → parse → dispatch → generate |

### UI 层 `UI/`
| 文件 | 层 | 说明 |
|---|---|---|
| `iPhoneAgent/UI/RootTabView.swift` | UI | 首屏底部 Tab 栏：聊天 / 相册 / 人脉设置；人脉设置 Tab 用 `Route` 统一路由 |
| `iPhoneAgent/UI/ContentView.swift` | UI | 「聊天」Tab 根：`NavigationStack` → 会话列表 → 对话详情 |
| `iPhoneAgent/UI/ConversationListView.swift` | UI | 会话列表，点击进入 `ChatView` |
| `iPhoneAgent/UI/ChatView.swift` | UI | 消息列表 + 中间态 + 输入栏，绑定 `ChatManager` |
| `iPhoneAgent/UI/Components/MessageBubble.swift` | UI | 消息气泡 |
| `iPhoneAgent/UI/Components/ToolCallView.swift` | UI | 工具调用中间态（“正在读取健康数据…” + spinner/完成） |
| `iPhoneAgent/UI/Components/ComposerBar.swift` | UI | 底部输入框 + 发送按钮 |

> **Photo 子系统与 Relateo 子系统**文件较多（相册聚类 / 场景 / 重复清理 / 人脉导入 / OCR / 图谱等），目录为 `iPhoneAgent/Photo/...` 与 `iPhoneAgent/Relateo/...`，职责与入口已在 §1.4 汇总，此处不再逐文件罗列。

### Siri 意图层 `Intents/`（主 target）
| 文件 | 层 | 说明 |
|---|---|---|
| `iPhoneAgent/Intents/AskAgentIntent.swift` | 意图 | `prompt` 参数，`openAppWhenRun`，路由 `ChatManager.send` |
| `iPhoneAgent/Intents/NewChatIntent.swift` | 意图 | 新建会话 |
| `iPhoneAgent/Intents/AnalyzeHealthIntent.swift` | 意图 | 健康分析意图（date/metric 参数） |
| `iPhoneAgent/Intents/FindPhotoIntent.swift` | 意图 | 照片检索意图（date 参数） |
| `iPhoneAgent/Intents/IntentModels.swift` | 意图 | 意图层共享值类型 / `SessionEntity` |
| `iPhoneAgent/Intents/AgentIntentHelpers.swift` | 意图 | 桥接 AppIntents ↔ `ChatManager`（取/建会话、格式化 dialog） |
| `iPhoneAgent/Intents/AgentShortcutsProvider.swift` | 意图 | `AppShortcutsProvider` 注册 Siri 短语（新增，参考 OpenMinis） |

### 测试 target `iPhoneAgentTests/`
| 文件 | 层 | 说明 |
|---|---|---|
| `iPhoneAgentTests/ModelEngineTests.swift` | 测试 | Mock 引擎确定性 + 流式；Gemma 桩抛错 |
| `iPhoneAgentTests/HealthServiceTests.swift` | 测试 | 注入 `HealthServicing` 替身验证解析/聚合 |
| `iPhoneAgentTests/PhotoServiceTests.swift` | 测试 | 注入 `PhotoServicing` 替身 |
| `iPhoneAgentTests/AgentToolTests.swift` | 测试 | `HealthTool`/`PhotoTool` 在 Mock 服务下产出预期 `ToolResult` |
| `iPhoneAgentTests/ChatManagerTests.swift` | 测试 | 端到端：send → 工具 → 结论；不依赖设备框架 |
| `iPhoneAgentTests/IntentTests.swift` | 测试 | `IntentParser` 解析 + 意图 `perform()` 路由 |

---

## 3. 数据结构与接口（类图 + 接口表）

> 完整类图见 `docs/class-diagram.mermaid`。

### 3.1 模型层接口（核心：`LocalModelEngine`）

```swift
// LocalModelEngine.swift
enum ModelRole: String, Codable, Sendable { case system, user, assistant, tool }

struct ModelMessage: Codable, Sendable {
    let role: ModelRole
    let content: String
    var toolName: String?          // role == .tool 时标注来源工具
}

enum ModelChunk: Sendable {
    case text(String)              // 增量文本
    case done                       // 流式结束标记
}

struct ModelConfig: Sendable {
    var maxTokens: Int = 512
    var temperature: Float = 0.7
    var weightsPath: String?       // Gemma 权重目录；Mock 忽略
}

protocol LocalModelEngine: Sendable {
    var id: String { get }             // "mock" / "gemma-mlx" / "remote"
    var displayName: String { get }
    func isReady() async -> Bool
    func load() async throws
    func generate(messages: [ModelMessage], config: ModelConfig) -> AsyncThrowingStream<ModelChunk, Error>
}
```

- `MockModelEngine`：`id="mock"`。构造函数 `init()`。`generate` 根据 messages 中 `tool` 回填内容，生成**确定性**结论并按词流式返回；不读权重、`load()` 为空实现。**（已被弃用：不再接入活跃推理路径；活跃引擎为 `AppleOnDeviceEngine` 与 `GemmaMLXEngine`，不可用时为 `NoopEngine`。）**
- `GemmaMLXEngine`：运行时 `canImport(MLXLLM)` 为真时 `import MLXLLM`，从 `config.weightsPath` 加载、逐 token 流式生成；未链接时退化为桩，`load()`/`generate` 抛 `AgentError.engineUnavailable`。
- `RemoteAPIClient`：`init(baseURL:)`；默认 `isEnabled=false`；提供 `generate` 同签名（可选回退，默认关闭）。

### 3.2 数据服务层接口

```swift
// 统一错误
enum AgentError: LocalizedError, Sendable {
    case permissionDenied(String)
    case healthDataUnavailable
    case photoLibraryUnavailable
    case modelNotReady
    case modelLoadFailed(String)
    case engineUnavailable(String)     // Gemma 未启用/缺包
    case toolExecutionFailed(String)
    case intentParseFailed
    case persistenceFailed(String)
    case invalidArgument(String)
}

// Permissions.swift
enum PermissionKind: CaseIterable { case health, photoLibrary, location }
struct Permissions {
    static func request(_ kind: PermissionKind) async throws
    static func status(_ kind: PermissionKind) async -> AuthorizationStatus
}

// HealthService.swift
struct HeartRateSample: Sendable { let bpm: Double; let date: Date }
struct WorkoutSummary: Sendable { let activity: String; let distanceKm: Double?; let energyKcal: Double?; let durationMin: Double; let startDate: Date }
struct SleepSummary: Sendable { let totalHours: Double; let bedtime: Date?; let wakeTime: Date? }
struct HealthSnapshot: Sendable { let startDate: Date; let endDate: Date; let steps: Double; let avgHeartRate: Double?; let restingHeartRate: Double?; let activeEnergyKcal: Double?; let workouts: [WorkoutSummary]; let sleep: SleepSummary? }
protocol HealthServicing: Sendable {
    func requestAuthorization() async throws
    func fetchSteps(in interval: DateInterval) async throws -> Double
    func fetchHeartRate(in interval: DateInterval) async throws -> [HeartRateSample]
    func fetchRestingHeartRate(in interval: DateInterval) async throws -> Double?
    func fetchActiveEnergy(in interval: DateInterval) async throws -> Double?
    func fetchWorkouts(in interval: DateInterval) async throws -> [WorkoutSummary]
    func fetchSleep(in interval: DateInterval) async throws -> SleepSummary?
    func fetchHealthSnapshot(days: Int) async throws -> HealthSnapshot
}
final class HealthService: HealthServicing { /* 封装 HKHealthStore：步数/心率/静息心率/活动能量/锻炼/睡眠 */ }

// PhotoService.swift
struct PhotoAsset: Sendable {
    let localIdentifier: String
    let creationDate: Date
    let pixelWidth: Int
    let pixelHeight: Int
}
protocol PhotoServicing: Sendable {
    func requestAuthorization() async throws
    func fetchPhotos(on date: Date, limit: Int) async throws -> [PhotoAsset]
    func fetchPhotos(in interval: DateInterval, limit: Int) async throws -> [PhotoAsset]
    func countPhotos(in interval: DateInterval) async throws -> Int
    func exportData(_ asset: PhotoAsset) async throws -> Data
}
final class PhotoService: PhotoServicing { /* 封装 PHAsset / PHImageManager */ }

// VisionService.swift
struct SceneClassification: Sendable { let label: String; let confidence: Float }
protocol VisionServicing: Sendable {
    func classifyScene(imageData: Data) async throws -> [SceneClassification]
    func recognizeText(imageData: Data) async throws -> [String]
}
final class VisionService: VisionServicing { /* 封装 VNImageRequestHandler */ }

// LocationService.swift（新增）
struct LocationSnapshot: Sendable { let place: String; let latitude: Double; let longitude: Double; let authStatus: String }
protocol LocationServicing: Sendable {
    func requestAuthorization() async throws
    func fetchCurrentPlace() async throws -> LocationSnapshot
}
final class LocationService: NSObject, CLLocationManagerDelegate, LocationServicing { /* 封装 CLLocationManager + CLGeocoder 逆地理编码 */ }
```

> 关键约定：Services 均为 `final class` 且**非 `@MainActor`**（可在后台线程调用框架）；测试通过 `HealthServicing`/`PhotoServicing`/`VisionServicing` 协议注入替身。

### 3.3 业务逻辑层接口/模型

```swift
// AgentIntent.swift
enum HealthMetric: String, Codable, Sendable { case steps, heartRate }
enum DateSpec: Sendable {
    case today, yesterday, thisWeek
    case specific(Date)
}
enum AgentIntent: Sendable {
    case analyzeHealth(metrics: Set<HealthMetric>, date: DateSpec)
    case findPhoto(date: DateSpec, analyze: Bool)
    case freeChat
}

// IntentParser.swift
struct IntentParser {
    func parse(_ text: String) -> AgentIntent   // 规则、确定性、可单测
}

// ToolDispatcher.swift
protocol AgentTool: Sendable {
    var name: String { get }
    func run(input: ToolInput) -> AsyncThrowingStream<ToolEvent, Error>
}
enum ToolEvent: Sendable {
    case status(String)          // “正在读取健康数据…”
    case result(ToolResult)
}
struct ToolResult: Sendable {
    let toolName: String
    let summary: String          // 人类可读中间结论（回填模型用）
    let payload: String?         // 结构化数据（JSON 文本），进入模型 prompt
}
struct ToolInput: Sendable {
    let intent: AgentIntent
}
final class ToolDispatcher: Sendable {
    init(health: HealthServicing, photo: PhotoServicing, vision: VisionServicing)
    func dispatch(_ intent: AgentIntent) -> AsyncThrowingStream<ToolEvent, Error>
}

// Tools/HealthTool.swift
final class HealthTool: AgentTool { /* 解析 DateSpec → DateInterval → HealthService → ToolResult */ }
// Tools/PhotoTool.swift
final class PhotoTool: AgentTool { /* fetchPhotos → 逐张 VisionService.classifyScene → ToolResult */ }

// Message.swift
struct Message: Codable, Identifiable, Sendable {
    let id: UUID
    let role: ModelRole            // 复用模型层角色
    var text: String
    var toolCall: ToolCallInfo?    // 中间态展示（工具名 + 状态 + 摘要）
    let createdAt: Date
}
struct ToolCallInfo: Codable, Sendable {
    let toolName: String
    var status: ToolStatus         // .running / .done / .failed
    var summary: String?
}
enum ToolStatus: String, Codable, Sendable { case running, done, failed }

struct Conversation: Codable, Identifiable, Sendable {
    let id: UUID
    var title: String
    let createdAt: Date
    var updatedAt: Date
    var messages: [Message]
}

// ConversationStore.swift
final class ConversationStore {
    func loadAll() throws -> [Conversation]
    func save(_ conversation: Conversation) throws
    func delete(_ id: UUID) throws
}

// AgentSession.swift
final class AgentSession {
    var conversation: Conversation
    let chatManager: ChatManager
}

// ChatManager.swift
@MainActor @Observable
final class ChatManager {
    var messages: [Message] = []
    var isProcessing: Bool = false
    var toolStatus: String? = nil
    let session: AgentSession

    init(session: AgentSession, engine: LocalModelEngine,
         toolDispatcher: ToolDispatcher, store: ConversationStore)

    func send(_ text: String) async          // 主流程：parse→dispatch→回填→generate
    func newSession() async
    func load(_ conversation: Conversation) async
}
```

### 3.4 UI 层关键类型

- `ContentView`：`NavigationStack { ConversationListView }`，导航到 `ChatView`；“新建对话”调用 `ChatManager.newSession()`。
- `ConversationListView`：`List(store.loadAll())` + `.navigationDestination`；点击 → `ChatView(conversation:)`。
- `ChatView`：`@State`/`@Bindable` 绑定 `ChatManager`；`ScrollView` 渲染 `MessageBubble`/`ToolCallView`；底部 `ComposerBar`。
- `MessageBubble`：`Message` → 左右气泡（user/assistant）。
- `ToolCallView`：展示 `ToolCallInfo`（spinner + 文案 + 完成态）。
- `ComposerBar`：`TextField` + 发送按钮 → `chatManager.send(text)`。
- `Theme`：`static let accent`, `static let bubbleUser`, `static let bubbleAssistant`, 字体/间距常量。

### 3.5 意图层

```swift
// AskAgentIntent.swift
struct AskAgentIntent: AppIntent {
    static var openAppWhenRun = true
    static var title: LocalizedStringResource = "问 Agent"
    @Parameter(title: "问题") var prompt: String
    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog
}
// NewChatIntent / AnalyzeHealthIntent / FindPhotoIntent：类似，参数不同，均复用 AgentIntentHelpers.route(...)
// AgentIntentHelpers.swift
enum AgentIntentHelpers {
    @MainActor static func route(_ prompt: String) async -> String   // 取/建 ChatManager → send → 返回 dialog
    @MainActor static func newChat() async -> String
}
// IntentModels.swift：SessionEntity(AppEntity) 供意图间传递会话
// AgentShortcutsProvider.swift：@available(iOS 17.0,*) AppShortcutsProvider 注册短语
```

---

## 4. 程序调用流程（时序图）

> 三张时序图见 `docs/sequence-diagram.mermaid`。

### 4.1 功能1：健康分析「分析我昨天的步数和心率」
用户 → `ChatManager.send` → `IntentParser.parse` → `ToolDispatcher.dispatch(.analyzeHealth)` → `HealthTool` → `HealthService.fetchSteps/fetchHeartRate` → `ToolEvent.status("正在读取健康数据…")` → `ToolEvent.result(数据)` → `ChatManager` 回填 `tool` 消息 → `LocalModelEngine.generate`（Mock 依据数据生成结论）→ 逐词 `ModelChunk.text` → 追加 `assistant` 消息。

### 4.2 功能2：照片分析「找 6 月 1 日的日落照片并分析」
用户 → `ChatManager.send` → `IntentParser`（抽取日期 6/1）→ `ToolDispatcher.dispatch(.findPhoto(date:.specific, analyze:true))` → `PhotoTool` → `PhotoService.fetchPhotos(on:limit:)` + `VisionService.classifyScene`（逐张）→ `ToolEvent.status("正在分析照片场景…")` → `ToolEvent.result(场景摘要)` → 回填 → `LocalModelEngine.generate` → 结论消息。

### 4.3 Siri 意图路径
`AskAgentIntent.perform()`（`@MainActor`）→ `AgentIntentHelpers.route(prompt)` → 取/建 `ChatManager` → `chatManager.send(prompt)` → 同 4.1/4.2 主流程；返回 `.result(dialog:)`。

---

## 5. 任务清单（按实现顺序）★

> 直接对应团队看板 #2~#7。每个任务 ≥3 个文件、按层分组、首个任务为工程骨架。
> 依赖图见文末 §5.1。

| 任务 | 名称 | 负责层 | 前置依赖 | 产出文件（节选） | 验收要点 |
|---|---|---|---|---|---|
| **T1** | 工程骨架 + Xcode 工程 | 工程/配置 | — | `project.pbxproj`, `Info.plist`, `iPhoneAgent.entitlements`, `iPhoneAgentApp.swift`, `App/AppEnvironment.swift`, `UI/Theme.swift`, `Assets.xcassets` | `xcodebuild -project iPhoneAgent.xcodeproj -scheme iPhoneAgent build` 通过；主 target + 测试 target 均建出；`IPHONEOS_DEPLOYMENT_TARGET=17.0`、`SWIFT_VERSION=5.9`、`ENABLE_BITCODE=NO`、`SWIFT_STRICT_CONCURRENCY=minimal`；`ENABLE_GEMMA_MLX` 默认 OFF |
| **T2** | 网络/模型层 | 模型 | T1 | `Model/LocalModelEngine.swift`, `MockModelEngine.swift`, `GemmaMLXEngine.swift`, `RemoteAPIClient.swift` | `MockModelEngine` 确定性流式输出；`GemmaMLXEngine` 未开启时桩抛 `engineUnavailable`；`AppEnvironment` 默认注入 Mock |
| **T3** | 数据服务层 | 服务 | T1 | `Services/Permissions.swift`, `HealthService.swift`, `PhotoService.swift`, `VisionService.swift` | 三个 `Servicing` 协议 + 实现；`requestAuthorization` 异步；HealthKit/PhotoKit/Vision 调用符合 iOS 17；非 `@MainActor` |
| **T4** | 业务逻辑层 | 业务 | T2, T3 | `Message.swift`, `AgentIntent.swift`, `IntentParser.swift`, `ToolDispatcher.swift`, `Tools/HealthTool.swift`, `Tools/PhotoTool.swift`, `ChatManager.swift`, `AgentSession.swift`, `ConversationStore.swift` | `IntentParser` 确定性；`ToolDispatcher` 经 `AsyncThrowingStream<ToolEvent>` 回报状态/结果；`ChatManager.send` 端到端串联；`ConversationStore` 读写 JSON |
| **T5** | UI 层 | UI | T1, T4 | `ContentView.swift`, `ConversationListView.swift`, `ChatView.swift`, `Components/MessageBubble.swift`, `Components/ToolCallView.swift`, `Components/ComposerBar.swift` | SwiftUI 聊天界面可运行；消息气泡 + 工具中间态 + 输入栏绑定 `ChatManager`；`@Observable` 状态正确驱动刷新 |
| **T6** | Siri 意图层 | 意图 | T4, T5 | `AskAgentIntent.swift`, `NewChatIntent.swift`, `AnalyzeHealthIntent.swift`, `FindPhotoIntent.swift`, `IntentModels.swift`, `AgentIntentHelpers.swift`, `AgentShortcutsProvider.swift` | 四个意图 `perform()` 经 `AgentIntentHelpers` 路由到 `ChatManager`；`AgentShortcutsProvider` 注册短语；编译通过 |
| **T7** | 单元测试 + 集成测试 | 测试 | T2~T6 | `ModelEngineTests.swift`, `HealthServiceTests.swift`, `PhotoServiceTests.swift`, `AgentToolTests.swift`, `ChatManagerTests.swift`, `IntentTests.swift` | `xcodebuild test` 全绿；Service 用协议替身；`ChatManagerTests` 不依赖设备框架；覆盖两条主流程 + Siri 路由 |

### 5.1 任务依赖图

```mermaid
graph TD
  T1[T1 工程骨架+Xcode工程]
  T2[T2 模型层]
  T3[T3 数据服务层]
  T4[T4 业务逻辑层]
  T5[T5 UI层]
  T6[T6 Siri意图层]
  T7[T7 测试]
  T1 --> T2
  T1 --> T3
  T2 --> T4
  T3 --> T4
  T1 --> T5
  T4 --> T5
  T4 --> T6
  T5 --> T6
  T2 --> T7
  T3 --> T7
  T4 --> T7
  T5 --> T7
  T6 --> T7
```

> 说明：本清单按团队看板拆为 7 个任务（而非通用 ≤5 上限），原因是每个任务对应一个完整层、文件数远大于 3，且需保持依赖清晰、便于工程师逐层实现与验收。前 6 个即看板 #2~#7，文档/提交为 #8（由本设计 + 实现共同支撑）。

---

## 6. 依赖包列表

| 包 / 框架 | 来源 | 引入方式 | 默认 |
|---|---|---|---|
| SwiftUI / Observation | 系统 | 无需 SPM | ✅ |
| AppIntents | 系统（iOS 16+） | 无需 SPM | ✅ |
| HealthKit / PhotoKit / Vision | 系统 | 无需 SPM | ✅ |
| Foundation / UIKit | 系统 | 无需 SPM | ✅ |
| **MLX 本地推理（`mlx-swift-lm` / `MLXLLM` / `MLXLMCommon` / `Tokenizers` / `MLXVLM`）** | SPM：`github.com/ml-explore/mlx-swift-lm`、`github.com/huggingface/swift-transformers` | Xcode Package Dependency（已写入 `project.pbxproj`，iPhoneAgent target 勾选 MLXLLM / MLXLMCommon / Tokenizers / MLXVLM） | ✅ 已链接；运行时 `canImport(MLXLLM)` / `isMLXLinked` 判定，未链接时 `GemmaMLXEngine` 退化为桩 |
| **Apple Foundation Models** | 系统框架（iOS 26+） | 无需 SPM；`AppleOnDeviceEngine.swift` 以 `canImport(FoundationModels)` 条件编译 | ✅ 设备内置，零权重；旧 SDK 下整文件排除 |
| XCTest | 系统（测试 target） | 测试 target 自带 | ✅ |

- **关键决策**：MLX 包已写入 `project.pbxproj` 并默认链接；`GemmaMLXEngine.swift` 以 `canImport(MLXLLM)` 在运行时判定是否可用，未链接时退化为抛 `engineUnavailable` 的桩，保证空克隆仍可编译运行。Apple 端侧引擎以 `canImport(FoundationModels)` 条件编译，旧 SDK 整文件排除。
- 远程回退 `RemoteAPIClient` 纯 `URLSession`，无第三方依赖，默认 `isEnabled=false`。

---

## 7. 共享知识（跨文件约定）

- **命名规范**：协议用 `XxxServicing` / `LocalModelEngine`；具体类 `XxxService` / `MockModelEngine` / `GemmaMLXEngine`；值类型 `XxxResult` / `XxxInput`；UI 组件 `XxxView` / `XxxBar`。
- **统一错误**：所有层抛出 `AgentError`（见 §3.2）；UI 层捕获后转为友好提示，不向上抛系统错误。
- **异步约定**：服务/工具/引擎方法均为 `async throws`；**UI 状态只在 `@MainActor` 修改**（`ChatManager`/`ChatView`）。跨隔离域传递的数据必须 `Sendable`（已用 `SceneClassification` 等包装 Vision 类型）。
- **引擎解析与切换点**：唯一入口在 `AppEnvironment.currentEngine`（计算属性），按 `EngineSettings.active` 与 `ModelManager.enabledModelID` 解析出 `AppleOnDeviceEngine` / `GemmaMLXEngine` / `NoopEngine`；`NoopEngine` 在二者皆不可用时抛出并给出引导（不回退演示数据）。`ChatManager` 每轮对话动态取 `currentEngine`，启用 / 切换模型后既有对话立即生效。
- **持久化格式**：`ConversationStore` 用 `JSONEncoder` 写入 `FileManager.default.urls(for:.documentDirectory).appending("conversations/<id>.json")`；`Conversation` 为 `Codable`；读写失败抛 `AgentError.persistenceFailed`。
- **流式回报**：工具状态/模型文本统一用 `AsyncThrowingStream`（`ToolEvent` / `ModelChunk`），UI 逐条消费，避免轮询。
- **并发模型**：`ChatManager.send` 在 `@MainActor` 启动 `Task`，内部 `await` 调用非隔离的 Services/Tools（后台执行），仅在拿到结果后回到主线程更新 `messages/toolStatus`。
- **权限**：首次用到健康/照片前由 `Permissions.request(...)` 触发；被拒则 `AgentError.permissionDenied` 并提示去设置。

---

## 8. 待明确事项（需用户在 Xcode / 真机确认）

1. **签名与 Team ID**：`project.pbxproj` 中 `DEVELOPMENT_TEAM` 需用户填入自己的 Apple Developer Team；本设计以占位 `$(DEVELOPMENT_TEAM)` / 空字符串给出，首次 build 需在 Xcode 选签名。
2. **真机权限弹窗**：HealthKit/PhotoKit 授权弹窗仅在真机/模拟器首次触发；Mock 引擎与测试不触发，但 UI 真机运行需用户实际授权。
3. **MLX Swift 包名与版本**：真实实现应 `import` 的模块名（如 `MLXLLM` 还是 `MLX`）及兼容 iOS 17 的版本，需用户在 Xcode 添加包时确认（本设计用 `#if` 隔离，未开启不影响编译）。
4. **Gemma 权重获取**：4-bit/2-bit 权重文件由用户后续提供，不进仓库；`ModelConfig.weightsPath` 默认指向 `Documents/gemma/` 或 App 沙盒，需用户放置并确认路径。
5. **Gemma 实际可用性 / 设备内存**：MLX 本地推理需较新设备与充足内存（建议 iPhone 15+ / 足够 RAM）；老设备应回退 Mock。需在真机验证。
6. **`application-groups`**：本设计默认不启用（entitlements 中注释可选）。若要做 Widget/Share 扩展再开启——当前单 target 不需要。
7. **`Assets.xcassets` 图标**：需用户放入正式 AppIcon；本设计留空占位，不影响编译。
8. **Siri 短语本地化**：`AgentShortcutsProvider` 短语用 `.applicationName` 占位；如需中文触发短语，需在 `zh-Hans.lproj/AppShortcuts.strings` 补充（参考 OpenMinis 做法）。
9. **`@Observable` 与 iOS 17 最低版本**：已对齐 `IPHONEOS_DEPLOYMENT_TARGET=17.0`；请勿引入 iOS 18-only API（如部分新 `Symbol`/新 `Observable` 特性）。

# PRD · 设置页 — 本地模型（Google Gemma 4）下载与管理

> 版本：v1.0（简单 PRD） · 语言：简体中文 · 负责人：产品经理（许清楚） · 状态：待评审

---

## 1. 项目信息

| 项 | 内容 |
| --- | --- |
| Language | 简体中文 |
| Programming Language | Swift / SwiftUI（Xcode 26）；UI 状态用 `ObservableObject` + `@Published`（受 Xcode 26 限制，**不用 `@Observable` 宏**），单元测试需 `@MainActor` |
| Project Name | `settings_local_model` |
| 关联工程 | `iPhoneAgent`（Swift/SwiftUI，分层架构：Model / Agent / Services / UI / Intents） |
| 现有关键设施 | `AppEnvironment`（DI 容器）、`LocalModelEngine` 协议、`MockModelEngine`（默认）、`GemmaMLXEngine`（桩，含 `#if ENABLE_GEMMA_MLX` 守卫）、`ModelConfig.weightsPath`、`Theme.swift`、`ConversationListView`、`ContentView`、`AgentError` |

### 导航说明（随首屏 Tab 化更新）
本功能随「设置」页并入 **人脉设置 Tab**：用户进入底部「人脉设置」Tab，点人脉库顶栏的齿轮即可进入「设置」，再进入「本地模型 / 已下载模型」管理区。（原设计稿的「对话列表齿轮进入设置」路径仍作为兜底保留。）

### 原始需求复述
在 App 内新增「设置」页面，用户启动后可在设置中进入「本地模型」管理区，完成：① 从模型目录展示可下载的 Google Gemma 4 本地模型（MLX 在 Apple Silicon/iOS 运行）；② 触发下载（从 HuggingFace 拉取权重分片 + tokenizer + config），含清晰进度、已下载/总大小、可取消/重试；③ 模型管理（已下载列表、占用存储、删除、标记启用）；④ 加载与启用（启用后对话引擎切到 `GemmaMLXEngine` 本地推理；未下载/未启用时由 `AppEnvironment` 解析为 `NoopEngine` 并给出引导，不回退演示数据）。

**真实可用模型项（2026 已发布，来自联网检索）：**
- **Gemma 4 E2B** — 4-bit MLX，约 2.5GB 下载，手机最适配，2B 有效参数
- **Gemma 4 E4B** — 4-bit MLX，约 3.6GB 下载，4B 有效参数，需较新机型
- HuggingFace 仓库示例：`mlx-community/gemma-4-e4b-4bit`（及对应 e2b 版本）；官方合集 `https://huggingface.co/collections/google/gemma-4`

### 硬性技术约束（违反即不可交付）
1. **默认构建不得依赖 `mlx-swift`**：真实 MLX 加载/推理逻辑必须置于 `#if ENABLE_GEMMA_MLX` 编译守卫后（`GemmaMLXEngine` 桩已如此），默认关闭，保证 `xcodebuild build`/`test` 在模拟器通过且不拉取数百 MB SPM 依赖。
2. **下载管理器纯 Swift/Foundation**（`URLSession`），不依赖 `mlx-swift`，必须可用 Mock `URLSession` 独立单测。
3. **Xcode 26 坑**：UI 用 `ObservableObject`+`@Published`；单测用 `@MainActor`。
4. **测试不回归**：现有 26 个测试须全绿，新增测试不得破坏。
5. **既有体验零侵入**：设置页融入现有 UI 风格（`Theme.swift`），「新建对话」等既有功能不受影响。

---

## 2. 产品定义

### 2.1 Product Goals（3 个清晰、正交目标）
1. **端侧闭环**：让用户无需离开 App、无需命令行，即可发现 / 下载 / 启用 Google Gemma 4 本地模型，实现数据不出设备的本地 AI 推理。
2. **可感知与可控**：下载与管理全过程对存储、网络、失败有清晰状态，用户可随时取消、重试、删除，始终掌握本地模型占用的空间。
3. **零侵入与可测试**：在默认（Mock）构建下新增功能不引入 `mlx-swift`、不改坏既有对话体验，且全部单元测试保持绿色、可被 Mock `URLSession` 覆盖。

### 2.2 User Stories
1. As a **注重隐私的用户**，I want 在手机本地下载并启用 Gemma 模型，so that 我的健康/照片数据无需上传云端即可被分析。
2. As a **存储空间敏感的用户**，I want 在设置中看到已下载模型占用空间并能一键删除，so that 我能及时释放 iPhone 存储。
3. As a **普通用户**，I want 从设置进入模型目录挑一个合适的 Gemma 模型下载，so that 我不必懂命令行或手动放置权重。
4. As a **网络不稳定的用户**，I want 下载中途可取消、失败能重试，so that 一次断网不会让我前功尽弃。
5. As a **未下载模型的用户**，I want 即使没有本地模型也能正常使用 App，so that 系统默认回退 `MockModelEngine` 而不报错。

---

## 3. 技术规范

### 3.1 Requirements Pool

#### P0 — Must have（交付基线，验收即门禁）
- **P0-1 设置入口**：在 `ContentView`/`ConversationListView` 新增「设置」入口（建议 `.topBarLeading` 齿轮按钮），进入 `SettingsView`；不得破坏既有「新建对话」（`.topBarTrailing`）与对话列表。
- **P0-2 模型目录展示**：`SettingsView` 内「本地模型」分组展示 Gemma 4 可下载项（至少 E2B、E4B），每行含：名称、量化（4-bit MLX）、预计下载体积（E2B≈2.5GB / E4B≈3.6GB）、适配说明（E2B 手机最适配 / E4B 需较新机型）、HF 仓库标识。数据来源为**内置静态目录**（离线可用默认值，首次可联网校验）。
- **P0-3 下载触发与进度**：点选模型 → 进入下载（`URLSession`）；必须展示：当前/总字节、百分比进度条、可**取消**、失败可**重试**；进度与状态经 `ObservableObject`+`@Published` 暴露给 UI。
- **P0-4 下载管理器纯 Swift/Foundation**：新增 `ModelDownloadManager`（仅 `URLSession`，不 `import mlx-swift`）；从 HF `resolve/main` 或 HF API 拉取该 MLX 仓库**全部权重分片 + tokenizer + config**；可用 Mock `URLSession` 独立单测。
- **P0-5 已下载模型管理**：列表展示已下载模型、占用存储大小、可标记「当前启用」、可删除（删除即释放沙盒存储并撤销其启用标记）。
- **P0-6 启用与引擎切换**：用户启用某已下载模型后，对话引擎切换为 `GemmaMLXEngine` 并加载该模型目录（沙盒内）进行本地推理；未下载或未启用则回退 `MockModelEngine`；对话/新建对话等既有功能不受影响。
- **P0-7 编译守卫合规**：真实 MLX 加载/推理逻辑置于 `#if ENABLE_GEMMA_MLX` 后；默认构建（关闭）不拉取 `mlx-swift`，模拟器 `xcodebuild build`/`test` 通过。
- **P0-8 测试不回归**：新增测试不得破坏现有 26 个测试；为 `ModelDownloadManager` 提供基于 Mock `URLSession` 的单元测试，为设置/模型状态机提供视图模型单测（`@MainActor`）。

#### P1 — Should have（增强体验/健壮性）
- **P1-1 清单动态获取**：模型文件清单优先经 HF tree API（`/api/models/{repo}/tree/main`）动态获取，回退到内置静态清单。
- **P1-2 并发/断点续传**：多分片并发下载 + 断点续传（Resume），改善 E4B 3.6GB 体验。
- **P1-3 启用态持久化**：用户选择的「当前启用」模型跨 App 重启保留（UserDefaults / 沙盒 JSON），重启后自动尝试加载。
- **P1-4 失败诊断**：复用 `AgentError`（`modelLoadFailed` / `engineUnavailable` / `modelNotReady`），在 UI 给出可操作提示。
- **P1-5 设置页框架**：`SettingsView` 预留其它分组（关于、隐私），当前仅实现「本地模型」分组，结构可扩展。

#### P2 — Nice to have（后续迭代）
- **P2-1 完整性校验**：下载后校验权重分片哈希/大小。
- **P2-2 存储不足预警**：可用空间低于模型体积时提前提示。
- **P2-3 下载速度/ETA 显示**。
- **P2-4 多模型管理**：启用一个自动停用其它（当前仅允许单启用）。
- **P2-5 远程回退**：启用失败时可回退 `RemoteAPIClient`（超出本需求，记录为后续）。

### 3.2 验收标准（可度量）
- 模拟器默认构建：`xcodebuild build` 与 `xcodebuild test` **全绿**，且不触发 `mlx-swift` 下载。
- 设置入口可见且可进入；目录正确显示 E2B/E4B 及体积与适配说明。
- 触发下载后进度从 0% 递增至 100%，中途「取消」可中止且无残留半文件；强制失败场景下「重试」可恢复。
- 删除已下载模型后，沙盒对应目录被清除、占用空间归零、启用标记撤销。
- 启用已下载模型后，新对话经 `GemmaMLXEngine` 推理（ENABLE_GEMMA_MLX=YES 真机验证）；默认/未启用时仍走 `MockModelEngine`，既有对话功能正常。
- `ModelDownloadManager` 的单测用 Mock `URLSession` 覆盖：成功、取消、网络错误重试、多分片聚合进度。

### 3.3 UI 设计稿 / 界面流

#### 3.3.1 导航与状态流（Mermaid）
```mermaid
flowchart TD
    A[对话列表 ConversationListView] -->|点击齿轮 .topBarLeading| B[SettingsView 设置]
    B --> C[本地模型 分组]
    C --> D[模型目录 ModelCatalogView<br/>可下载 E2B / E4B]
    C --> E[已下载模型 DownloadedModelsView<br/>管理 / 启用 / 删除]
    D -->|点选 + 下载| F[下载中 DownloadProgressView<br/>进度 / 取消 / 重试]
    F -->|完成| E
    E -->|标记启用| G[加载 GemmaMLXEngine<br/>沙盒模型目录]
    G -->|成功| H[引擎 = Gemma 本地推理]
    G -->|失败 / 未下载 / 未启用| I[回退 MockModelEngine]
    H --> J[对话 / 新建对话 使用本地模型]
    I --> J
```

#### 3.3.2 关键界面 ASCII 草图（复用 `Theme` 视觉常量，融入现有风格）

**SettingsView（设置）**
```
┌─────────────────────────────────┐
│ 设置                      ⌘      │  ← 顶栏（返回 + 标题）
│ ─────────────────────────────── │
│ 本地模型                        │
│   管理 Gemma 4 本地模型下载      │ →  (进入 本地模型 区)
│ ─────────────────────────────── │
│ 关于 iPhoneAgent                 │
│ 隐私                             │
└─────────────────────────────────┘
```

**ModelCatalogView（模型目录 · 可下载）**
```
┌─────────────────────────────────┐
│ 本地模型                ‹ 设置    │
│ ─────────────────────────────── │
│ 可下载                          │
│ ┌─────────────────────────────┐ │
│ │ Gemma 4 E2B        [下载]   │ │
│ │ 4-bit MLX · ≈2.5GB          │ │
│ │ 手机最适配 · 2B 参数          │ │
│ └─────────────────────────────┘ │
│ ┌─────────────────────────────┐ │
│ │ Gemma 4 E4B        [下载]   │ │
│ │ 4-bit MLX · ≈3.6GB          │ │
│ │ 需较新机型 · 4B 参数          │ │
│ └─────────────────────────────┘ │
│ ─────────────────────────────── │
│ 已下载                          │
│ （见 DownloadedModelsView）      │
└─────────────────────────────────┘
```

**DownloadProgressView（下载中）**
```
┌─────────────────────────────────┐
│ 下载 Gemma 4 E2B         ‹ 取消  │
│ ┌─────────────────────────────┐ │
│ │ ▓▓▓▓▓▓▓▓▓▓░░░░  62%         │ │  ← 进度条（@Published 驱动）
│ └─────────────────────────────┘ │
│ 1.55 GB / 2.50 GB               │
│ 速度 8.2 MB/s · 剩余约 1 分 10 秒│
│ [ 取消 ]   [ 重试 ]（失败时可用） │
└─────────────────────────────────┘
```

**DownloadedModelsView（已下载 · 管理/启用）**
```
┌─────────────────────────────────┐
│ 已下载模型               ‹ 设置   │
│ ┌─────────────────────────────┐ │
│ │ ● Gemma 4 E2B  2.51 GB      │ │  ← ● = 当前启用
│ │   [启用中]        [删除]     │ │
│ └─────────────────────────────┘ │
│ ┌─────────────────────────────┐ │
│ │ ○ Gemma 4 E4B  3.62 GB      │ │  ← ○ = 未启用
│ │   [启用]          [删除]     │ │
│ └─────────────────────────────┘ │
│ 当前引擎：Gemma（MLX 本地）      │  ← 回退时显示 Mock
└─────────────────────────────────┘
```

#### 3.3.3 集成要点
- 入口按钮样式复用 `Theme`（accent / `systemImage: "gearshape"`），与现有「新建对话」`.topBarTrailing` 对称放在 `.topBarLeading`。
- 新增视图均为独立 `View` + 对应 `ObservableObject` 视图模型（`@MainActor`），通过 `AppEnvironment` 获取 `ModelDownloadManager` / `ModelManager`，不修改既有 `ChatView`/`ConversationListView` 业务逻辑。
- 下载文件落地于沙盒**独立目录**（见 Open Question 2），与默认 Mock 路径解耦，避免误加载。

---

## 4. 待确认问题（Open Questions）

1. **引擎运行时切换机制（关键架构决策）**：当前 `AppEnvironment.engine` 为 `let`，在 `init` 时按 `ENABLE_GEMMA_MLX` 固定，无法在运行时在 Gemma↔Mock 间切换。建议方案待架构师确认：
   - **方案 A**：`AppEnvironment` 新增 `modelManager`（`ModelManager`），暴露 `activeEngine() -> LocalModelEngine`；`ChatManager` 在 `generate` 时动态取 `AppEnvironment.shared.activeEngine()`，而非持有固定引用（改动 `ChatManager`/`AppEnvironment`）。
   - **方案 B**：新增 `HybridEngine` 包裹器实现 `LocalModelEngine`，内部按「是否启用且已加载 Gemma」转发到 Gemma 或 Mock；对 `ChatManager` 改动最小。
2. **沙盒存储根目录**：`GemmaMLXEngine` 桩当前用 `Documents/gemma/`，建议改为 `Documents/models/<modelId>/`（与默认 Mock 构建路径解耦）。需确认并同步到下载落盘路径。
3. **`load()` 缺路径参数**：`LocalModelEngine.load()` 签名为 `load() async throws`，无目录入参；而 `ModelConfig.weightsPath` 存在但未在 `load()` 使用。需确认：是给 `load(modelDirectory:)` 加参，还是先经 `ModelManager` 设置引擎目标目录再 `load()`。
4. **模型目录数据来源**：内置静态 JSON（我们维护 E2B/E4B 文件清单，离线优先）还是每次联网拉 HF tree API？推荐「静态清单 + 联网校验」（P1-1）。
5. **启用态持久化范围**：「当前启用」是否跨 App 重启自动恢复加载（P1-3）？还是每次启动需手动启用？决定持久化与启动加载逻辑。
6. **模拟器测试策略**：模拟器无法真跑 MLX（无权重/无 `ENABLE_GEMMA_MLX`）。建议用 `MockModelEngine` 与 `GemmaMLXEngine` 桩双实现 + 协议注入覆盖「引擎切换」；真实推理仅在真机 + `ENABLE_GEMMA_MLX=YES` 验证。
7. **删除已启用模型**：是否立即把运行中对话切回 `MockModelEngine` 并提示用户？建议「是」。
8. **后台下载**：MVP 是否支持 App 退后台继续下载？建议 MVP 不做，记录为后续。

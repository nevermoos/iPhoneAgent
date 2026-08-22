# iPhoneAgent 交互文档（Interaction Design）

> 版本：v1.0 · 面向产品 / 设计 / 交互 / 研发 · 与 `DOC/prd.md`、`DOC/system_design.md` 配套
> 最后更新：2026-08-25（随代码重构：首屏改为底部 Tab 栏 聊天 / 相册 / 人脉设置）
> 关联视觉稿：`DOC/design/iPhoneAgent-UI-Prototype.html`（整合设计原型）

---

## 1. 交互总原则

1. **首屏即 Tab，零门槛**：App 启动后直接落在底部 Tab 栏，用户第一步就是在「聊天 / 相册 / 人脉设置」三个高频入口间切换，无需先经过引导页或登录。
2. **端侧优先、隐私可见**：所有分析在本地完成，UI 持续传达「数据不出设备」——聊天空态、相册整理态、设置隐私说明均强化这一心智。
3. **状态可感知**：长任务（模型下载、相册分析、引擎加载）必须有进度 / 中间态，绝不让用户面对空白或假性完成。
4. **视觉分区隔离**：聊天与人脉为浅色，相册为暗色；三 Tab 通过各自设计系统（Theme / PMColor / Relateo Tokens）保持统一质感但互不串色。

---

## 2. 全局导航结构

```
iPhoneAgentApp (WindowGroup)
└── RootTabView  ← 首屏，底部 Tab 栏
    ├── [聊天]      ContentView (NavigationStack)
    │               └── ConversationListView  →  ChatView（对话详情）
    │                   └── [齿轮] SettingsView（旧路径，仍保留作为兜底入口）
    │
    ├── [相册]      AlbumListView (NavigationStack, 暗色)
    │               ├── PersonClusterView        人物分组
    │               ├── SceneCategoryView        场景分组
    │               ├── DuplicateCleanupView     相似 / 重复清理
    │               ├── PhotoGridView            我的相簿 / 分组网格
    │               ├── PhotoDetailView          照片详情
    │               └── AnalysisProgressView     端侧分析进度
    │
    └── [人脉设置]  NavigationStack(path: libraryPath)
                    ├── PersonLibraryView  ← 人脉库主页
                    │   └── [齿轮] → SettingsView（设置主入口）
                    ├── PersonDetailView / PersonEditView
                    ├── PersonClusterDetailView（人脸聚类详情）
                    ├── PhotoClusterResultView（相册聚类导入结果）
                    ├── AddSourceView（添加人脉：通讯录 / 微信 / 相册 / 手动 / AI）
                    ├── AIAnalysisImporterView（AI 智能补全）
                    └── RelationshipGraphView（人脉图谱）
```

> **导航约定**
> - 聊天、相册内部各自用 `NavigationStack` 做页面压栈。
> - 人脉设置 Tab 用**单一 `NavigationStack` + `Route` 路由表**（统一在 `RootTabView.destination(for:)` 注册目的地），人脉库主页与所有子页、设置页都走同一条栈，保证 Tab 切换时栈状态不丢。

---

## 3. 首屏与首次启动

```
┌──────────────────────────────────────┐
│ [聊天]   [相册]   [人脉设置]   ← Tab 栏 │
│ ──────────────────────────────────── │
│  (聊天 Tab 默认选中)                  │
│                                        │
│   💡 你的端侧 AI 助手                  │
│   所有推理都在本机完成…               │
│   [引擎状态徽标]                       │
│   ┌────────────┐                      │
│   │ 分析我最近一周的健康数据 │         │  ← 建议 chips
│   ├────────────┤                      │
│   │ 我手机里有哪些照片？     │         │
│   └────────────┘                      │
│   ──────────────────                  │
│   [ 输入框………… ]  [➤]                │  ← ComposerBar
└──────────────────────────────────────┘
```

**首次启动行为（`RootTabView.bootstrap()`）**
1. 异步申请相册权限（`PhotoLibraryManager.requestAccess`）。
2. 预热相册分析进度（`AppContainer.shared.progressRepo.load()`）。
3. 相册后台分析任务已在 `iPhoneAgentApp.init` 中通过 `BackgroundTaskConfig.register()` 注册，进入后台后断点续算 / 每日增量。

---

## 4. 分 Tab 交互说明

### 4.1 聊天（端侧 AI 对话）

**空态（首屏英雄态）**：应用图标切片 + 问候语 + 引擎状态徽标 + 4 条建议 chips。
**有消息态**：消息气泡 + 工具调用卡（「正在读取健康数据…」带 spinner，完成后转完成态）+ 底部 `ComposerBar`。
**多模态**：已启用支持多模态的本地模型时，ComposerBar 出现「+」选图（`PhotosPicker`），选图后以降采样 JPEG 随文本一起发送。
**流式**：模型逐词流式渲染；工具状态以中间卡逐条回报。
**重新生成**：有 assistant 消息且非处理中时，顶部出现 ↻ 按钮。
**引擎不可用**：顶部显示提示条（红色），说明原因并引导去设置启用引擎。

```
ChatView（有消息）
┌──────────────────────────────────────┐
│ 对话标题                        [↻]   │
│ ──────────────────────────────────── │
│ 🔧 正在读取健康数据…  ◌              │  ← ToolCallView
│ ┌──────────────┐                      │
│ │ 你：分析昨天步数 │  →(右对齐气泡)   │
│ └──────────────┘                      │
│ ┌──────────────┐                      │
│ │ AI：昨天你走了 8,420 步… │(左对齐)  │  ← 流式渲染
│ └──────────────┘                      │
│ [ 输入… ] [📎] [➤/■]                 │  ← ComposerBar
└──────────────────────────────────────┘
```

### 4.2 相册（本地照片智能整理 · 暗色）

**主页**：大标题「相册」+ 副标题（已整理张数）+ Hero 卡（端侧 AI 已整理 N 张 / 识别出 M 位人物 / K 个场景，点入看分析进度）+ 「智能整理」分组（人物 / 场景 / 相似重复）+ 「我的相簿」分组（系统相簿列表）。
**子页**：人物 / 场景分类页、相似重复清理页、相簿网格（`PhotoGridView`）、照片详情、分析进度。
**视觉**：暗色背景（`PMColor.background`）+ 渐变强调色 hero 卡 + 圆角卡片行。

```
AlbumListView（暗色）
┌──────────────────────────────────────┐
│ 相册                          本地端侧整理 │
│ ┌──────────────────────────────────┐ │
│ │ ✨端侧 AI  已为你整理 3,210 张照片 │ │  ← Hero 卡（渐变）
│ │ 识别出 12 位人物 · 8 个场景标签    │ │
│ │            查看分析进度 ›          │ │
│ └──────────────────────────────────┘ │
│ 智能整理                              │
│ ┌────┐ 人物      端侧识别      ›    │ │
│ ┌────┐ 场景      端侧分类      ›    │ │
│ ┌────┐ 相似/重复 清理释放空间  ›    │ │
│ 我的相簿                              │
│ ┌────┐ 最近项目  3,210 张     ›    │ │
│ ┌────┐ 收藏      42 张        ›    │ │
└──────────────────────────────────────┘
```

### 4.3 人脉设置（人脉关系库 + 设置 · 浅色）

**人脉库主页**：大标题「人脉库」+ 人数副标题 + 右侧「人脉图谱 / 添加人脉 / ⚙」操作胶囊 + 搜索框 + 标签筛选条 + 「最近添加」分区头 + 网格 / 列表切换 + 人脉卡（头像 / 姓名 / 备注 / 标签）。
**设置入口**：点右上角 ⚙ 齿轮 → `SettingsView`（沿人脉设置 Tab 的同一导航栈压入）。
**导入**：点「添加人脉」→ `AddSourceView`（通讯录 / 微信截图 OCR / 相册人脸聚类 / 手动 / AI 智能补全）。
**详情 / 编辑**：点人脉卡 → `PersonDetailView`；编辑 → `PersonEditView`。
**图谱**：点「人脉图谱」→ `RelationshipGraphView`。

```
PersonLibraryView（人脉设置 Tab 主页，浅色）
┌──────────────────────────────────────┐
│ 人脉库            12 位联系人          │
│        [人脉图谱][+添加人脉][⚙]       │  ← 操作胶囊 + 齿轮
│ [🔍 搜索姓名、备注或标签        ]      │
│ [ 全部 ][ 家人 ][ 同事 ][ 好友 ]       │  ← 标签筛选条
│ 最近添加                  [▦]/[≡]     │
│ ┌────┐ ┌────┐ ┌────┐                │  ← 人脉网格
│ │ 头像│ │ 头像│ │ 头像│                │
│ │ 张三│ │ 李四│ │ 王五│                │
│ └────┘ └────┘ └────┘                │
└──────────────────────────────────────┘

SettingsView（由人脉库 ⚙ 进入）
┌──────────────────────────────────────┐
│ ‹ 人脉库            设置              │
│ ┌──────────────────────────────────┐ │
│ │ 🔒 数据权限                ›      │ │
│ │ 🧠 本地模型                ›      │ │
│ └──────────────────────────────────┘ │
│ 推理引擎                              │
│ ┌──────────────────────────────────┐ │
│ │ 🧩 推理引擎  [Apple/本地模型 ▾]  │ │
│ │    ● 可用 / ○ 不可用             │ │
│ └──────────────────────────────────┘ │
│ 思考模式 / 外观 / 已下载模型 / 关于   │
└──────────────────────────────────────┘
```

---

## 5. 关键交互模式

| 模式 | 触发 | 表现 | 兜底 |
|---|---|---|---|
| 工具调用中间态 | 聊天命中本地数据意图 | ToolCallView 显示「正在读取 XX…」+ spinner，完成后转完成态 | 失败 → 红色提示，不阻塞对话 |
| 流式生成 | 模型返回 | 逐词追加到 assistant 气泡 | 取消 → ComposerBar 变 ■ 停止 |
| 引擎不可用 | 未配置可用引擎 | 顶部红条 + 原因，引导去设置 | 绝不返回演示数据 |
| 相册后台分析 | App 进后台 | `BGProcessingTask` 断点续算 / 每日增量 | 前台首启动先预热进度 |
| 本地模型下载 | 设置 → 本地模型 → 下载 | 进度条 + 已下/总大小 + 取消/重试 | 失败可重试，取消无残留 |
| 人脸 / 人脉导入 | 添加人脉 → 相册聚类 / 微信 OCR | 进度 + 结果预览（`PhotoClusterResultView` / `WeChatOCRImportView`） | 解析失败给出可重试提示 |
| 外观切换 | 设置 → 外观 | 系统 / 浅色 / 深色即时生效（`@AppStorage`） | — |

---

## 6. 屏幕清单（与代码视图对照）

| 屏幕 | 代码视图 | 所属 Tab | 说明 |
|---|---|---|---|
| 聊天主页 | `ContentView` → `ConversationListView` | 聊天 | 会话列表 + 隐私说明卡 |
| 对话详情 | `ChatView` | 聊天 | 流式对话 + 工具中间态 + ComposerBar |
| 消息气泡 | `MessageBubble` | 聊天 | 左/右气泡 |
| 工具中间态 | `ToolCallView` | 聊天 | 「正在读取…」状态卡 |
| 输入栏 | `ComposerBar` | 聊天 | 文本 + 选图 + 发送/停止 |
| 相册主页 | `AlbumListView` | 相册 | Hero 卡 + 智能整理 + 我的相簿 |
| 人物分组 | `PersonClusterView` | 相册 | 端侧人脸聚类 |
| 场景分组 | `SceneCategoryView` / `SceneAlbumView` | 相册 | 端侧场景分类 |
| 相似/重复 | `DuplicateCleanupView` | 相册 | 清理释放空间 |
| 相簿网格 | `PhotoGridView` | 相册 | 系统相簿浏览 |
| 照片详情 | `PhotoDetailView` | 相册 | 单张查看 + 端侧分析 |
| 分析进度 | `AnalysisProgressView` | 相册 | 端侧分析状态 |
| 人脉库主页 | `PersonLibraryView` | 人脉设置 | 搜索 / 筛选 / 网格·列表 |
| 人脉详情 | `PersonDetailView` | 人脉设置 | 详情 + 关联照片 + 动态 |
| 人脉编辑 | `PersonEditView` | 人脉设置 | 编辑信息 |
| 添加人脉 | `AddSourceView` | 人脉设置 | 多来源导入入口 |
| AI 补全导入 | `AIAnalysisImporterView` | 人脉设置 | 本地 AI 智能补全 |
| 人脸聚类结果 | `PhotoClusterResultView` | 人脉设置 | 相册聚类导入预览 |
| 人脉图谱 | `RelationshipGraphView` | 人脉设置 | 关联可视化 |
| 设置 | `SettingsView` | 人脉设置（⚙ 进入） | 引擎 / 权限 / 模型 / 外观 |
| 数据权限 | `PermissionsView` | 设置 | 健康/照片/位置授权 |
| 模型目录 | `ModelCatalogView` | 设置 | 可下载本地模型 |
| 已下载模型 | `DownloadedModelsView` | 设置 | 启用 / 删除 |

---

## 7. 视觉语言速览

- **聊天 / 人脉（浅色）**：主强调色 `Theme.accent` = `#6366F1`（indigo-500），辅助 `#8B5CF6`；圆角卡片、毛玻璃 pill、系统字体 PingFang SC。
- **相册（暗色）**：`PMColor` 体系，强调渐变 `PMColor.accentGradient`，暗色背景 `PMColor.background`，圆角 16~20 卡片。
- **人脉（浅色，Relateo Tokens）**：`Color.appPrimary` / `appTextPrimary` / `fillSecondary` 等语义色，大标题 34pt bold，胶囊操作按钮。
- **Tab 栏**：`RootTabView` 统一 `.tint(Theme.accent)`；相册 Tab 强制 `.preferredColorScheme(.dark)`，保证暗色视觉不被系统外观覆盖。

---

## 8. 与视觉稿的差异说明（待对齐）

`DOC/design/iPhoneAgent-UI-Prototype.html` 为早期整合原型，其 Tab 顺序为「照片 / 人脉 / 关系图谱 / 模型 / 设置」，与当前代码（聊天 / 相册 / 人脉设置）不一致。原型应随本次交互模型更新：
- Tab 收敛为 3 个（聊天 / 相册 / 人脉设置）；
- 移除独立的「模型 / 设置」Tab，模型与设置并入「人脉设置」Tab 的设置页；
- 「关系图谱」作为「人脉设置」内的子页保留。

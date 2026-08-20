# iPhoneAgent

> 一个**完全运行在 iPhone 端侧**的本地 AI Agent。它在你的设备上分析健康、运动、睡眠、地理位置与照片等本地数据，也能回答常规的对话问题——所有推理都在手机本地完成，**不上传任何隐私数据**。

---

## 它能做什么（产品视角）

iPhoneAgent 把"本地 AI 推理"和"本地隐私数据"连接起来，让你用自然语言问手机：

| 能力 | 示例问法 | 数据来源 |
|---|---|---|
| 健康体征分析 | "我今天走了多少步？心率怎么样？" | HealthKit（步数/心率/静息心率/活动能量） |
| 运动分析 | "我最近运动了多少？" | HealthKit（锻炼记录） |
| 睡眠分析 | "昨晚睡了多久？" | HealthKit（睡眠） |
| 地理位置 | "我现在在哪？" | CoreLocation + 逆地理编码 |
| 照片分析 | "找找最近拍的照片并分析内容" | PhotoKit + Vision 端侧视觉（场景分类/文字识别） |
| 常规对话 | "帮我写一段文案" | 本地模型 |

**核心体验**：当问题涉及本地数据时，App 会先调用对应系统框架拿到**真实数据**，再把结构化数据交给本地模型生成结论；纯闲聊则直接交给本地模型。

---

## 隐私承诺

- **端侧优先**：模型与推理默认全部在设备本地（Mock 演示引擎 / 可插拔的 Gemma·MLX 引擎）。
- **数据不出设备**：健康、位置、照片等敏感数据只在本地读取、本地分析，不通过网络上传。
- **按需授权**：健康、照片、位置均为系统授权，未授权时对应功能优雅降级并提示。

---

## 快速开始

1. 用 Xcode 打开 `iPhoneAgent.xcodeproj`（部署目标 iOS 17.0+，建议真机或带隐私数据的模拟器）。
2. 进入底部 **人脉设置** Tab，点右上角齿轮进入 **设置 → 数据权限**，分别授予 健康 / 照片 / 位置 权限。
3. 在 **人脉设置 → 设置 → 本地模型** 中，下载并**启用**一个端侧模型（Apple 端侧模型 iOS 26+，或下载 Gemma / Qwen 等 MLX 本地模型；未配置可用引擎时聊天会引导你去启用，不会返回演示数据）。
4. 在对话页输入问题，或从快捷建议中选择一条本地数据分析示例开始。

> 关于"启用模型"：启用操作**只切换当前推理引擎的标记**，不会删除任何已下载的模型权重。

---

## 项目结构（清晰分层）

工程采用**四层 + Siri 意图层**的清晰架构，目录职责单一、易于扩展：

```
iPhoneAgent/
├── App/                      # 应用入口与依赖装配
│   ├── iPhoneAgentApp.swift  # @main 入口
│   └── AppEnvironment.swift  # 共享单例容器（模型/服务/调度器装配）
├── Model/                    # 模型层（可插拔推理引擎）
│   ├── LocalModelEngine.swift# 引擎协议与统一消息/流式类型
│   ├── MockModelEngine.swift # 默认离线演示引擎（可编译/可测试）
│   ├── GemmaMLXEngine.swift  # 可选 Gemma·MLX 真实端侧引擎（条件引入）
│   ├── ModelManager.swift    # 模型下载/启用/删除/持久化
│   └── ModelDownloadManager* # 下载与权重目录管理
├── Services/                 # 数据服务层（封装系统框架，暴露 async 接口）
│   ├── HealthService.swift   # HealthKit：步数/心率/静息心率/活动能量/锻炼/睡眠
│   ├── PhotoService.swift    # PhotoKit：按时间区间检索与导出
│   ├── VisionService.swift   # Vision：端侧场景分类与文字识别
│   ├── LocationService.swift # CoreLocation：当前位置 + 逆地理编码
│   └── Permissions.swift     # 统一权限申请与状态查询
├── Agent/                    # 业务逻辑层（会话/意图/工具编排）
│   ├── AgentSession.swift    # 会话模型
│   ├── AgentIntent.swift     # 意图定义（健康/运动/睡眠/照片/位置/闲聊）
│   ├── IntentParser.swift    # 自然语言 → 意图
│   ├── ToolDispatcher.swift  # 意图 → 工具路由
│   ├── ChatManager.swift     # 对话编排（工具回填 + 模型生成）
│   └── Tools/                # 具体工具实现（health/photo/location）
├── UI/                       # UI 层（SwiftUI）
│   ├── ChatView.swift        # 对话界面 + 快捷建议
│   ├── SettingsView.swift    # 设置
│   ├── PermissionsView.swift # 数据权限面板
│   ├── DownloadedModelsView* # 模型管理（下载/启用/删除）
│   └── ModelCatalogView*     # 模型目录
├── Intents/                  # Siri / 快捷指令意图层（可选）
└── Model/ModelTypes 等       # 类型与持久化

iPhoneAgentTests/            # 测试（通过协议 Mock 掉服务层）
docs/                        # 架构设计 / 产品需求 / 图表
```

---

## 技术架构要点

- **模型可插拔**：统一协议 `LocalModelEngine`，运行时在 `AppleOnDeviceEngine`（iOS 26+ 设备内置）与 `GemmaMLXEngine`（MLX 本地权重）间解析；二者皆不可用时为 `NoopEngine`（给出引导，不返回演示数据）。MLX 以 SPM 包链接、`canImport(MLXLLM)` 运行时判定，Apple 端侧以 `canImport(FoundationModels)` 条件编译。
- **工具编排不依赖原生 function-calling**：由 `IntentParser` + `ToolDispatcher` + `Tools` 在业务层完成，因此逻辑确定性、可测试、可脱离设备框架跑通核心逻辑。
- **流式体验**：模型流式输出、工具状态（"正在读取健康数据…"）以 `AsyncThrowingStream` 逐条回报，UI 逐字渲染。
- **测试友好**：`Services` 通过 `Servicing` 协议注入 Mock，`iPhoneAgentTests` 覆盖引擎、服务、工具、意图与对话编排。

---

## 文档导航

- `docs/system_design.md` —— 分层架构设计 + 任务分解（面向工程师）
- `docs/prd.md` —— 产品需求文档（面向产品/需求）
- `docs/interaction-design.md` —— 交互文档（导航结构 / 分 Tab 交互 / 屏幕清单）
- `docs/class-diagram.mermaid` / `docs/sequence-diagram.mermaid` —— 类图与时序图

---

## 开发与贡献

```bash
# 编译（无需签名，便于 CI / 快速验证）
xcodebuild -scheme iPhoneAgent -configuration Debug \
  -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build

# 跑测试
xcodebuild test -scheme iPhoneAgent -destination 'platform=iOS Simulator,name=iPhone 15'
```

提交信息建议遵循现有风格：`fix:` / `feat(services):` / `feat(agent):` 等，便于追溯。

---

## 许可证

本项目仅供学习与端侧 AI 研究使用。涉及 HealthKit / PhotoKit / CoreLocation 等权限的功能需在真机或具备隐私数据的模拟器上才能体现完整效果。

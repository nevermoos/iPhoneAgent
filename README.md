# iPhoneAgent

iPhone 端的本地 AI Agent 应用（Swift / SwiftUI，Xcode 26）。采用分层架构，
以本地模型为引擎，读取并分析手机的健康数据与本地照片，通过简洁的 Chatbot 界面对话返回结论。

## 功能

- **健康数据分析**：对话中提及步数、心率等，由模型后台调用 HealthKit 数据后分析并返回结论。
- **照片场景分析**：按日期（如「6月1日的日落照片」「2024-05-20 的照片」）检索本地照片，
  经 Vision 做场景/物体分类与 OCR，自动分析后通过对话框返回。
- **现代 Chatbot 界面**：支持新建对话、流式回复、工具调用中间态展示（「正在读取健康数据…」）。
- **Siri / 快捷指令**：通过 App Intents 暴露「提问 / 分析健康 / 找照片 / 新建对话」等意图。

## 架构（分层）

```
UI 层 (SwiftUI)        ChatView / ConversationListView / ContentView + 组件
   │
业务编排层 (Agent)      ChatManager(@MainActor) → IntentParser → ToolDispatcher
   │                        │
模型引擎层 (Model)      LocalModelEngine 协议
                        ├─ MockModelEngine（默认，确定性、可离线跑）
                        ├─ GemmaMLXEngine（#if ENABLE_GEMMA_MLX 守卫，桩）
                        └─ RemoteAPIClient（云端 API 预留）
   │
服务层 (Services)       HealthService(HealthKit) / PhotoService(PhotoKit) / VisionService(Vision)
   │
Siri 意图层 (AppIntents) AskAgent / AnalyzeHealth / FindPhoto / NewChat + Shortcuts Provider
```

详细设计见 [`docs/system_design.md`](docs/system_design.md)、
[`docs/class-diagram.mermaid`](docs/class-diagram.mermaid)、
[`docs/sequence-diagram.mermaid`](docs/sequence-diagram.mermaid)。

## 构建与运行

- 环境：**Xcode 26**（本工程在 Xcode 26.6 / iOS 17+ 验证）。
- 打开 `iPhoneAgent.xcodeproj`。
- 选择 `iPhoneAgent` scheme，运行到 **iOS 模拟器**或**真机**。
- ⚠️ 真机运行需：在 Signing & Capabilities 中设置你的 **Team**；
  Bundle ID 当前为占位 `com.example.iPhoneAgent`，请改为你自己的标识；
  若用到健康数据需开启 **HealthKit** capability（`Resources/iPhoneAgent.entitlements` 已含）。

> 默认引擎为 `MockModelEngine`——无需任何模型权重即可编译、运行与测试。

## 接入本地模型 Google Gemma

真实本地推理通过 [MLX Swift](https://github.com/ml-explore/mlx-swift) 实现，默认构建**不含**该依赖，
以保证工程开箱即编译。启用步骤：

1. 通过 Swift Package Manager 添加 `mlx-swift`（及 `mlx-swift-examples` 中的 LLM 工具链）。
2. 在 `AppEnvironment` / Build Settings 中定义编译条件 **`ENABLE_GEMMA_MLX=1`**，
   使 `GemmaMLXEngine` 走真实分支（`#if ENABLE_GEMMA_MLX`）。
3. 配置 Gemma 权重路径（4-bit 量化权重），由 `GemmaMLXEngine` 加载。
4. 未启用该宏时，`GemmaMLXEngine` 会优雅地抛出 `AgentError.engineUnavailable`，
   App 回退到 Mock 引擎，保证可用性。

> 注：公开可用的本地权重为 Gemma 2 / Gemma 3 系列；「gemma4」需以实际发布的权重为准。

## 测试

单元测试位于 `iPhoneAgentTests`，使用 `xcodebuild test` 运行（共 26 例，全部通过）：

```bash
xcodebuild test -scheme iPhoneAgent \
  -configuration Debug \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro'
```

覆盖：意图解析、日期规约、HealthTool / PhotoTool 流式与 payload、ChatManager 端到端编排、
Mock 引擎确定性流式、Gemma 桩降级、Vision 空数据守卫。

## 隐私

健康与照片数据均在设备本地读取与分析，默认不离开设备（Remote API 仅为可选项，默认不启用）。
首次使用会在系统层请求 HealthKit / 照片库授权。

## 目录

```
iPhoneAgent/        App 源码（Agent / Model / Services / UI / Intents / Resources）
iPhoneAgentTests/   单元测试
docs/               架构与图示
scripts/            pbxproj 检查/规范化辅助脚本
```

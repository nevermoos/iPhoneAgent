// iPhoneAgent · Model Layer
// MLX 本地推理引擎：基于 mlx-swift 生态（ml-explore/mlx-swift-lm）在 Apple 芯片上
// 跑本地 MLX 格式权重（Gemma / Qwen / Llama 等 4-bit 量化模型），流式生成。
//
// ── 接入方式（已写入 project.pbxproj，Xcode 打开即解析）──────────────────────
//   project.pbxproj 已写入 SPM 包引用：
//     • ml-explore/mlx-swift-lm  → 产品 MLXLLM、MLXLMCommon
//     • huggingface/swift-transformers → 产品 Tokenizers（提供本地词元加载器）
//   确认 iPhoneAgent target 已勾选 MLXLLM / MLXLMCommon / Tokenizers 三个 Framework。
//
// ── 本地词元（Tokenizer）加载 ──────────────────────────────────────────────
//   mlx-swift-lm 的 loadContainer 需要一个具体 TokenizerLoader。本文件用
//   swift-transformers 的 AutoTokenizer 实现 SwiftTransformersTokenizerLoader，
//   把本地目录中的 tokenizer.json / tokenizer_config.json 读成词元器并桥接到
//   MLXLMCommon.Tokenizer 协议，无需私有 fork 或额外下载器。
//
// ── 兜底行为 ───────────────────────────────────────────────────────────────
//   当包未链接时，canImport(MLXLLM) 为 false，本文件退化为抛出 engineUnavailable
//   的桩，保证空克隆即可编译运行；包链接后即为真实流式推理。
//
// API 严格对齐当前 mlx-swift-lm（main）：
//   LLMModelFactory.shared.loadContainer(from:using:) → ModelContainer
//   container.prepare(input:) → LMInput
//   container.generate(input:parameters:) → AsyncStream<Generation>
//   switch generation { case .chunk(let text): ... }

import Foundation

// MARK: - chat_template 补丁（独立于 MLX，纯文件 IO，可在所有平台工作）

/// 若 tokenizer_config.json 缺 chat_template，或现有 chat_template 与该 model_type
/// 不兼容（如旧 bug 给 Gemma 注入了 Qwen ChatML 模板），按 model_type 注入
/// 该模型族的原生 chat_template 到磁盘配置文件。
///
/// 提取为 file-level 函数（不依赖 MLX），便于单元测试在任何环境（模拟器/未链接 MLX）
/// 都能跑；同时让 SwiftTransformersTokenizerLoader.load 调用同一份逻辑。
func patchChatTemplate(in directory: URL) {
    let fm = FileManager.default
    let tokenizerConfigURL = directory.appendingPathComponent("tokenizer_config.json")
    let configURL = directory.appendingPathComponent("config.json")

    // 1) 读 config.json 获取 model_type
    guard fm.fileExists(atPath: configURL.path),
          let configData = try? Data(contentsOf: configURL),
          let config = try? JSONSerialization.jsonObject(with: configData) as? [String: Any] else {
        return
    }
    let modelType = ((config["model_type"] as? String) ?? "").lowercased()
    let architectures = (config["architectures"] as? [String])?.first?.lowercased() ?? ""
    guard let correctTemplate = nativeChatTemplate(for: modelType, architectures: architectures) else {
        return
    }

    // 2) 读 tokenizer_config.json
    guard fm.fileExists(atPath: tokenizerConfigURL.path),
          let data = try? Data(contentsOf: tokenizerConfigURL),
          let cfg = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
        return
    }

    // 3) 判断是否需要 patch
    let existingTemplate = cfg["chat_template"] as? String
    let existingMarker = cfg[kChatTemplatePatchMarkerKey] as? String
    var needsPatch = false
    var patchReason = ""
    if existingTemplate == nil {
        needsPatch = true
        patchReason = "chat_template 缺失"
    } else if existingMarker != nil {
        if existingTemplate != correctTemplate {
            needsPatch = true
            patchReason = "旧注入模板与当前正确模板不符"
        }
    } else if let tpl = existingTemplate,
              !isChatTemplateCompatible(tpl, for: modelType) {
        needsPatch = true
        patchReason = "现有模板与 modelType=\(modelType) 不兼容（旧 patch 注入的错误模板）"
    }

    guard needsPatch else { return }

    // 4) 写回正确的原生模板
    var patched = cfg
    patched["chat_template"] = correctTemplate
    patched[kChatTemplatePatchMarkerKey] = modelType
    if let out = try? JSONSerialization.data(withJSONObject: patched, options: []) {
        try? out.write(to: tokenizerConfigURL, options: .atomic)
        #if DEBUG
        print("[MLX] patched chat_template for \(modelType): \(patchReason)")
        #endif
    }
}

/// Patch 标记字段的 JSON key。
let kChatTemplatePatchMarkerKey = "_iphoneagent_patched_template"

/// 判断现有 chat_template 是否与指定 model_type 的原生格式兼容。
/// 用于识别旧 bug 留下的「错误模板」并强制替换。
func isChatTemplateCompatible(_ template: String, for modelType: String) -> Bool {
    let mt = modelType.lowercased()
    if mt.contains("gemma") {
        return template.contains("<start_of_turn>")
            && !template.contains("<|im_start|>")
            && !template.contains("<|im_end|>")
    }
    if mt.contains("qwen") {
        return template.contains("<|im_start|>")
            && !template.contains("<start_of_turn>")
    }
    if mt.contains("llama") {
        return template.contains("<|start_header_id|>")
            && !template.contains("<start_of_turn>")
            && !template.contains("<|im_start|>")
    }
    return true
}

/// 把连续的 system 消息合并到第一条 user 消息里（前置 + `[System]...[/System]` 标记）。
///
/// Gemma 系列对单独的 system turn 支持不佳（mlx-community 的 Gemma 4 仓库连 chat_template
/// 都没带就是证据）：把 system 内容包装成 `<start_of_turn>user\n{content}<end_of_turn>`
/// 后，模型会把它当用户输入并复读（用户截图里出现 `<start_of_turn>user\n你只知道...`、
/// `Thinking Process:...Constraint:...Goal:...` 这种循环输出就是这个原因）。
///
/// 这里把 system 内容用 `[System]...\n[/System]\n\n` 包裹后前缀到第一条 user 消息，
/// Gemma 训练时见过这种格式（HF transformers 的 Gemma chat template 也是这么做的），
/// 模型能正确理解上下文而不复读。
///
/// - 如果没有 user 消息但有 tool 消息，把 system 前缀到第一条 tool 消息；
/// - 如果完全没有非 system 消息，丢弃 system（不会构造空对话）。
///
/// 提取为 file-level 独立函数（不依赖 MLX），便于在模拟器单测。
func mergeSystemIntoFirstUser(_ messages: [ModelMessage]) -> [ModelMessage] {
    guard messages.contains(where: { $0.role == .system }) else { return messages }
    var systemParts: [String] = []
    var result: [ModelMessage] = []
    var inserted = false
    for m in messages {
        if m.role == .system {
            let trimmed = m.content.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { systemParts.append(trimmed) }
            continue
        }
        let prefix = systemParts.joined(separator: "\n\n")
        if !inserted, !prefix.isEmpty, (m.role == .user || m.role == .tool) {
            // 把合并后的 system 内容前缀到第一条 user/tool 消息
            let merged = "[System]\n" + prefix + "\n[/System]\n\n" + m.content
            // 关键：保留原消息的 images——多模态 user 消息带的图片必须随内容一起保留，
            // 否则下游 chatMessages 构造的 Chat.Message.images 为空，VLM 模板插不出
            // 图片占位符，与视觉 processor 产出的 frame 数不匹配，报
            // "number of placeholder tokens does not match number of frames"。
            result.append(ModelMessage(role: m.role, content: merged,
                                       toolName: m.toolName, images: m.images))
            inserted = true
            systemParts = [] // 已消费
        } else {
            result.append(m)
        }
    }
    return result
}

/// 思考过程流式过滤器（file-level，独立于 MLX，可在任何环境单测）。
///
/// Qwen3 / Qwen3.5 系列在 `enable_thinking=true` 时会把推理过程包在
/// think 起始/结束标签（thinkOpen / thinkClose）内输出，思考结束后再吐最终答案，
/// 形如：[thinkOpen]思考过程...[thinkClose]最终答案
/// 用户要求「无论思考模式开关是否开启，输出时都不需要思考过程，直接呈现结果」。
/// 本过滤器在流式 chunk 上做状态机匹配，丢弃 thinkOpen..thinkClose 之间的内容，
/// 只把 thinkClose 之后（或从未进入 thinking 区段）的最终答案 yield 给上层 UI。
///
/// 跨 chunk 边界处理：当 buffer 末尾可能是标签前缀（如只有 `<` 或 `<th`）时，
/// 保留该前缀到下次 feed 再判定，避免把一个被拆成两半的标签误判为普通文本输出。
/// 流结束时调用 flush：若停在 outside 状态，把残留 buffer 当普通文本输出；
/// 若停在 inside_think 状态，丢弃（模型被打断、thinking 未闭合）。
struct ThinkFilter {
    /// thinking 起始标签（Qwen3 / Qwen3.5 原生格式：左尖括号 + think + 右尖括号）。
    /// 用 Unicode 转义构造，避免字面量被工具链误处理；internal 便于单测引用同一来源。
    static let thinkOpen = "\u{3C}think\u{3E}"
    /// thinking 结束标签（左尖括号 + /think + 右尖括号）。
    static let thinkClose = "\u{3C}/think\u{3E}"

    private var buffer: String = ""
    private var inThink: Bool = false

    /// 喂入一段流式文本，返回应当展示的「最终答案」部分（thinking 区块已剔除）。
    mutating func feed(_ piece: String) -> String {
        buffer += piece
        var output = ""
        // 循环处理：一次 feed 可能跨越多个标签边界。
        var progressed = true
        while progressed {
            progressed = false
            if inThink {
                if let range = buffer.range(of: Self.thinkClose) {
                    // 丢弃 thinkOpen..thinkClose 之间内容，从 thinkClose 之后继续。
                    buffer.removeSubrange(buffer.startIndex..<range.upperBound)
                    inThink = false
                    progressed = true
                } else {
                    // 末尾可能是 thinkClose 前缀 → 保留它，丢弃其余。
                    let keep = Self.tailPrefixLength(of: Self.thinkClose, in: buffer)
                    if keep > 0 {
                        buffer = String(buffer.suffix(keep))
                    } else {
                        buffer = ""
                    }
                }
            } else {
                if let range = buffer.range(of: Self.thinkOpen) {
                    // thinkOpen 之前的内容输出，然后进入 thinking 区段。
                    output += String(buffer[buffer.startIndex..<range.lowerBound])
                    buffer.removeSubrange(buffer.startIndex..<range.upperBound)
                    inThink = true
                    progressed = true
                } else {
                    // 末尾可能是 thinkOpen 前缀 → 保留它，前面的输出。
                    let keep = Self.tailPrefixLength(of: Self.thinkOpen, in: buffer)
                    if keep > 0 {
                        let cutIndex = buffer.index(buffer.endIndex, offsetBy: -keep)
                        output += String(buffer[buffer.startIndex..<cutIndex])
                        buffer = String(buffer.suffix(keep))
                    } else {
                        output += buffer
                        buffer = ""
                    }
                }
            }
        }
        return output
    }

    /// 流结束时调用：返回残留的「应展示」内容（仅在 outside 状态时输出残留 buffer）。
    /// 若停在 inside_think 状态（thinking 未闭合即被取消），丢弃 buffer。
    mutating func flush() -> String {
        if inThink {
            buffer = ""
            return ""
        }
        let out = buffer
        buffer = ""
        return out
    }

    /// buffer 末尾有多少字符是 `target` 的前缀（最多 target.count - 1）。
    /// 用于跨 chunk 标签边界判定：例如 buffer 末尾是 `<th`（3 字符），
    /// 而 target=`<thought>`，则返回 3（保留到下次再判定）。
    private static func tailPrefixLength(of target: String, in buffer: String) -> Int {
        let maxOverlap = min(buffer.count, target.count - 1)
        var n = maxOverlap
        while n > 0 {
            let suffix = buffer.suffix(n)
            if target.hasPrefix(suffix) { return n }
            n -= 1
        }
        return 0
    }
}

/// 按 model_type 返回该模型族的原生 chat_template。
func nativeChatTemplate(for modelType: String, architectures: String) -> String? {
    if modelType.contains("gemma") || architectures.contains("gemma") {
        // Gemma 模板简化版：
        // 1. assistant 角色映射为 model（Gemma 原生角色名）。
        // 2. 不再单独处理 system（Swift 端 mergeSystemIntoFirstUser 已把 system 内容前缀到
        //    第一条 user 消息），避免 system 内容被包装成 `<start_of_turn>user` turn 后被
        //    模型当用户输入复读（用户截图里的 thinking 循环根因）。
        // 3. tool 消息也走 user 通道，因为 Gemma 训练时没见 tool role。
        // 4. add_generation_prompt 追加 `<start_of_turn>model\n`，触发 Gemma 开始生成回复。
        return """
{{ bos_token }}{% for message in messages %}{% if message['role'] == 'assistant' %}{% set role = 'model' %}{% elif message['role'] == 'tool' %}{% set role = 'user' %}{% else %}{% set role = message['role'] %}{% endif %}{{ '<start_of_turn>' + role + '\\n' + message['content'] | trim + '<end_of_turn>\\n' }}{% endfor %}{% if add_generation_prompt %}{{ '<start_of_turn>model\\n' }}{% endif %}
"""
    }
    if modelType.contains("qwen") || architectures.contains("qwen") {
        return """
{% for message in messages %}{% if message['role'] == 'system' %}{{ '<|im_start|>system\\n' + message['content'] + '<|im_end|>\\n' }}{% elif message['role'] == 'user' %}{{ '<|im_start|>user\\n' + message['content'] + '<|im_end|>\\n' }}{% elif message['role'] == 'assistant' %}{{ '<|im_start|>assistant\\n' + message['content'] + '<|im_end|>\\n' }}{% elif message['role'] == 'tool' %}{{ '<|im_start|>tool\\n' + message['content'] + '<|im_end|>\\n' }}{% endif %}{% endfor %}{% if add_generation_prompt %}{{ '<|im_start|>assistant\\n' }}{% endif %}
"""
    }
    if modelType.contains("llama") || architectures.contains("llama") {
        return """
{% for message in messages %}{{ '<|start_header_id|>' + message['role'] + '<|end_header_id|>\\n\\n' + message['content'] | trim + '<|eot_id|>' }}{% endfor %}{% if add_generation_prompt %}{{ '<|start_header_id|>assistant<|end_header_id|>\\n\\n' }}{% endif %}
"""
    }
    return nil
}

/// MLX 真实推理是否可用：
/// 1. 编译期必须能 import mlx-swift-lm 三个模块；
/// 2. 运行环境不能是 iOS 模拟器——MLX 的 C++ Metal 后端在 `Device::Device()` 里做
///    `std::string(device_->architecture()->name()->utf8String())`，模拟器上该链路返回
///    nullptr，`std::string(nullptr)` 触发 libc++ `_LIBCPP_ASSERT_NON_NULL` → SIGABRT，
///    进程被杀，Swift 层无法 catch（这不是 throw，是 abort）。这是 mlx-swift 的已知限制
///    （参考 Fullmoon-iOS 同款崩溃）。因此模拟器必须走桩，给「请用真机」的友好提示。
#if canImport(MLXLLM) && canImport(MLXLMCommon) && canImport(MLXVLM) && canImport(Tokenizers) && !targetEnvironment(simulator)
import CoreImage
import MLX
import MLXLLM
import MLXLMCommon
import MLXVLM
import Tokenizers
let isMLXLinked: Bool = true
#else
let isMLXLinked: Bool = false
#endif

/// 运行时探测 mlx-swift 是否已链接（保留旧名兼容既有引用，现指向上面的常量）。
/// 注意：模拟器上恒为 false，避免任何 MLX API 被调用导致 Metal 初始化崩溃。

/// MLX 本地推理引擎。支持任何 MLX 格式模型（Gemma/Qwen/Llama…），
/// 名字保留 GemmaMLXEngine 以兼容既有引用；行为与模型无关。
struct GemmaMLXEngine: LocalModelEngine {
    let id = "gemma-mlx"
    let displayName = "Gemma（MLX 本地）"
    private let weightsPath: String?

    /// weightsPath 为沙盒内模型目录绝对路径；nil 时沿用默认候选。
    init(weightsPath: String? = nil) {
        self.weightsPath = weightsPath
    }

    private func defaultCandidates() -> [URL] {
        let documents = FileManager.default
            .urls(for: .documentDirectory, in: .userDomainMask).first
        return [
            documents?.appendingPathComponent("models", isDirectory: true),
            documents?.appendingPathComponent("gemma", isDirectory: true),
            Bundle.main.url(forResource: "gemma", withExtension: nil, subdirectory: "models")
        ].compactMap { $0 }
    }

    private func resolvedURL() -> URL? {
        // 关键修复：MLX 内部使用 `URL.relativePath` 拼 `for model '.../...'` 这条错误信息，
        // 如果构造的 URL 是相对路径（如 `documents/models/<id>`），`relativePath` 会被截断为
        // `models/<id>`，导致下游读取 config.json 失败而报错形如
        // `Error reading 'config.json' for model 'models/<id>'`。
        // 必须显式构造**绝对 file URL**，并以 isDirectory: true 声明语义。
        if let p = weightsPath, FileManager.default.fileExists(atPath: p) {
            let absPath: String
            if p.hasPrefix("/") {
                absPath = p
            } else {
                // 兜底：极少情况下 weightsPath 传进来是相对路径（如测试代码），用当前工作目录补全。
                absPath = (FileManager.default.currentDirectoryPath as NSString)
                    .appendingPathComponent(p)
            }
            return URL(fileURLWithPath: absPath, isDirectory: true)
        }
        return defaultCandidates().first {
            FileManager.default.fileExists(atPath: $0.path)
        }
    }

    /// 判断权重目录里的模型是否属于 Qwen 系列（读 config.json 的 model_type / architectures）。
    /// 纯 Foundation 文件 IO，不依赖 MLX，便于在桩分支也能调用。
    /// 用于决定是否在 user 消息末尾注入 `/no_think` 硬开关（Qwen3 系列特有，Gemma/Llama 不识别）。
    nonisolated private static func isQwenModel(at url: URL) -> Bool {
        let configURL = url.appendingPathComponent("config.json")
        guard let data = try? Data(contentsOf: configURL),
              let cfg = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return false
        }
        let modelType = ((cfg["model_type"] as? String) ?? "").lowercased()
        let architectures = (cfg["architectures"] as? [String])?.first?.lowercased() ?? ""
        return modelType.contains("qwen") || architectures.contains("qwen")
    }

    /// 判断权重目录里的模型是否为多模态（VLM）模型。
    /// 判据：目录下存在 `preprocessor_config.json`（视觉预处理器配置）——mlx-vlm 转换的
    /// 多模态模型（Qwen3.5-2B/4B-MLX）都会带此文件；纯文本模型（Gemma/Qwen3-0.6B 等）没有。
    /// 纯 Foundation 文件 IO，不依赖 MLX。
    /// 决定带图消息是否走 VLMModelFactory（加载视觉塔）路径。
    nonisolated private static func isVLMModel(at url: URL) -> Bool {
        let preprocessor = url.appendingPathComponent("preprocessor_config.json")
        return FileManager.default.fileExists(atPath: preprocessor.path)
    }

    #if canImport(MLXLLM) && canImport(MLXLMCommon) && canImport(MLXVLM) && canImport(Tokenizers) && !targetEnvironment(simulator)

    func isReady() async -> Bool {
        await MLXRuntimeCache.shared.isLoaded(path: resolvedURL()?.path)
    }

    func load() async throws {
        guard let url = resolvedURL() else {
            throw AgentError.modelLoadFailed(
                "未找到 MLX 权重目录：\(weightsPath ?? "默认候选")"
            )
        }
        try await MLXRuntimeCache.shared.load(at: url)
    }

    func generate(messages: [ModelMessage], config: ModelConfig) -> AsyncThrowingStream<ModelChunk, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    // 多模态推理：若本轮带图且模型是 VLM（目录有 preprocessor_config.json），
                    // 则用 VLMModelFactory 升级容器（加载视觉塔）；纯文本模型忽略图片。
                    // cache.load 的「升级」语义：已加载文本容器 → 首次带图时升级为 VLM；
                    // VLM 容器也能跑纯文本，故文本轮次不会降级回 LLM，避免反复 reload。
                    let url = resolvedURL()
                    let hasImages = messages.contains { !$0.images.isEmpty }
                    let needsVLM = hasImages && (url.map { Self.isVLMModel(at: $0) } ?? false)
                    if let url {
                        try await MLXRuntimeCache.shared.load(at: url, asVLM: needsVLM)
                    }
                    let container = try await MLXRuntimeCache.shared.container()

                    // 关键修复：先把 system 内容合并到第一条 user 消息（Gemma 4 不擅长处理
                    // 单独的 system turn），再转成 MLXLMCommon.Chat.Message，避免模型收到
                    // `<start_of_turn>user\n{system 内容}<end_of_turn>` 后把它当用户输入复读、
                    // 陷入循环输出 thinking/constraint/goal 等 system 提示词内容。
                    // mergeSystemIntoFirstUser 是 file-level 函数，独立于 MLX。
                    var merged = mergeSystemIntoFirstUser(messages)

                    // 思考模式开关：关闭时（默认）对 Qwen 系列在最后一条 user 消息末尾注入
                    // `/no_think` 硬开关，让模型尽量不生成 thinking token，节省推理时间与显存。
                    // 对 Gemma / Llama 等无 thinking 概念的模型不注入（避免被复读/误解）。
                    // 注意：无论开关是否开启，流式输出都会经 ThinkFilter 过滤掉
                    // thinkOpen..thinkClose 区块，UI 直接呈现最终答案。
                    if !config.enableThinking,
                       let url,
                       Self.isQwenModel(at: url),
                       let lastUserIdx = merged.lastIndex(where: { $0.role == .user }) {
                        let original = merged[lastUserIdx]
                        merged[lastUserIdx] = ModelMessage(
                            role: .user,
                            content: original.content + " /no_think",
                            toolName: original.toolName,
                            images: original.images)
                    }

                    let chat = Self.chatMessages(from: merged)

                    var userInput = UserInput(chat: chat)
                    // VLM 图片：把 user 消息附带的 JPEG Data 转 CIImage 喂给视觉塔。
                    // Qwen3VL processor 会把图片 token 插入到 chat 模板（chat_template.jinja，
                    // swift-transformers 优先加载该文件，覆盖 tokenizer_config 的纯文本模板）
                    // 对应的 <image> 占位处。
                    if needsVLM {
                        // 关键：frames 来源必须与占位符来源（chat = chatMessages(from: merged)）
                        // 完全同源同序——都从 merged 取，保证数量与顺序一致，否则
                        // replacePaddingTokens 会因 placeholderRanges.count != frames.count 抛
                        // "number of placeholder tokens does not match number of frames"。
                        let imageData = merged.flatMap { $0.images }
                        let ciImages: [UserInput.Image] = imageData.compactMap { data in
                            guard let ci = CIImage(data: data) else { return nil }
                            return UserInput.Image.ciImage(ci)
                        }
                        if !ciImages.isEmpty {
                            userInput.images = ciImages
                        }
                    }

                    let prepared = try await container.prepare(input: userInput)

                    var parameters = GenerateParameters()
                    parameters.temperature = Float(config.temperature)
                    parameters.topP = 0.9
                    parameters.maxTokens = config.maxTokens

                    let stream = try await container.generate(input: prepared, parameters: parameters)

                    // 流式过滤思考过程：丢弃 `⚙Input`...`</thought>` 区块，
                    // 只把最终答案 yield 给 UI（用户要求「输出时不显示思考过程」）。
                    var thinkFilter = ThinkFilter()
                    for await generation in stream {
                        if Task.isCancelled { break }
                        switch generation {
                        case .chunk(let text):
                            let piece = String(text)
                            if !piece.isEmpty {
                                let out = thinkFilter.feed(piece)
                                if !out.isEmpty {
                                    continuation.yield(.text(out))
                                }
                            }
                        case .info, .toolCall, .rejectedToolCall:
                            break
                        }
                    }
                    // 流结束：flush 残留 buffer（outside 状态下未匹配到 thinkOpen 的尾巴）。
                    // 若停在 inside_think 状态（被打断/未闭合），flush 会丢弃，不输出残缺 thinking。
                    let tail = thinkFilter.flush()
                    if !tail.isEmpty {
                        continuation.yield(.text(tail))
                    }
                    continuation.yield(.done)
                    continuation.finish()
                } catch is CancellationError {
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// 将本工程的 ModelMessage 映射为 MLXLMCommon.Chat.Message。
    ///
    /// 多模态关键修复：必须把 ModelMessage.images 转成 UserInput.Image 挂到对应
    /// Chat.Message.images 上。原因：Qwen3VLProcessor.prepare 里，
    /// Qwen3VLMessageGenerator.generate(message:) 读的是 **Chat.Message.images**
    /// 来生成 `[{"type":"image"}]` 内容项 → chat 模板据此插入
    /// `<|vision_start|><|image_pad|><|vision_end|>` 占位符；而视觉 processor 产出的
    /// frame 数来自顶层 UserInput.images。两者必须相等，否则抛
    /// "number of placeholder tokens does not match number of frames"。
    static func chatMessages(from messages: [ModelMessage]) -> [Chat.Message] {
        messages.map { m in
            // Data → CIImage → UserInput.Image（tool 消息不带图片）。
            let images: [UserInput.Image] = m.images.compactMap { data in
                guard let ci = CIImage(data: data) else { return nil }
                return UserInput.Image.ciImage(ci)
            }
            switch m.role {
            case .system:
                return Chat.Message.system(m.content, images: images)
            case .user:
                return Chat.Message.user(m.content, images: images)
            case .assistant:
                return Chat.Message.assistant(m.content, images: images)
            case .tool:
                return Chat.Message.tool(m.content)
            }
        }
    }


    #else
    // 未链接 mlx-swift-lm 或运行在 iOS 模拟器：桩实现，保证工程可编译且不崩溃。
    // 模拟器上 MLX 的 C++ Metal 后端会 SIGABRT（见文件头注释），必须走桩。
    func isReady() async -> Bool { false }

    func load() async throws {
        throw AgentError.engineUnavailable(Self.unavailableReason)
    }

    func generate(messages: [ModelMessage], config: ModelConfig) -> AsyncThrowingStream<ModelChunk, Error> {
        AsyncThrowingStream { continuation in
            continuation.finish(throwing: AgentError.engineUnavailable(Self.unavailableReason))
        }
    }

    private static var unavailableReason: String {
        #if targetEnvironment(simulator)
        return "iOS 模拟器不支持 MLX 推理（Metal GPU 限制）。请连接 iPhone 真机后重试。"
        #else
        return "MLX 本地引擎未启用：尚未链接 mlx-swift-lm 包。请在 Xcode 添加 ml-explore/mlx-swift-lm 与 huggingface/swift-transformers，并勾选 MLXLLM / MLXLMCommon / MLXVLM / Tokenizers 四个框架。"
        #endif
    }
    #endif
}

// MARK: - 本地词元加载器（桥接 swift-transformers → MLXLMCommon）

#if canImport(MLXLLM) && canImport(MLXLMCommon) && canImport(MLXVLM) && canImport(Tokenizers) && !targetEnvironment(simulator)

/// 用 swift-transformers 的 AutoTokenizer 从本地模型目录加载词元器，
/// 并桥接到 MLXLMCommon.Tokenizer 协议。
///
/// 关键修复（解决「推理输出乱码 + 大量 IM-END」的真因）：
/// `mlx-community/gemma-4-*-4bit` 与 `Qwen3.5-4B-MLX-4bit` 的 `tokenizer_config.json`
/// **没有 `chat_template` 字段**。上一版修复曾注入了一个「通用 ChatML」模板（用
/// `<|im_start|>`/`<|im_end|>` 标记），但对 **Gemma 模型是致命错误**——Gemma 的 tokenizer
/// 不认识 `<|im_start|>`/`<|im_end|>` 这些 Qwen 专有 special tokens，会把它们拆成普通子词碎片
/// 编码；模型训练时用的是 `<start_of_turn>`/`<end_of_turn>` 格式，收到碎片化的错误标记后
/// 生成崩溃成反复输出 `<|im_end|>` 文本 → 用户看到满屏「IM-END」乱码。
///
/// 正确修复：读取 `config.json` 的 `model_type`，为每种模型族注入其**原生** chat_template
/// （Gemma 用 `<start_of_turn>`/`<end_of_turn>`，Qwen 用 `<|im_start|>`/`<|im_end|>`），
/// 确保模板里的 special tokens 与该模型 tokenizer 词汇表一致，模型能正确理解对话结构。
struct SwiftTransformersTokenizerLoader: TokenizerLoader {
    func load(from directory: URL) async throws -> any MLXLMCommon.Tokenizer {
        // 先按 model_type 补丁磁盘上的 tokenizer_config.json（注入正确的原生 chat_template），
        // 再加载，确保内存里的 tokenizer 自带与模型匹配的 chat_template。
        // patch 逻辑是 file-level 的纯文件 IO 函数（patchChatTemplate(in:)），
        // 独立于 MLX 链接，便于在任何环境单测。
        patchChatTemplate(in: directory)
        let base: any Tokenizers.Tokenizer = try await AutoTokenizer.from(modelFolder: directory)
        return TokenizerShim(base: base)
    }
}

/// 把 swift-transformers.Tokenizer 转发给 MLXLMCommon.Tokenizer。
private struct TokenizerShim: MLXLMCommon.Tokenizer {
    let base: any Tokenizers.Tokenizer

    func encode(text: String, addSpecialTokens: Bool) -> [Int] {
        base.encode(text: text, addSpecialTokens: addSpecialTokens)
    }

    func decode(tokenIds: [Int], skipSpecialTokens: Bool) -> String {
        base.decode(tokens: tokenIds, skipSpecialTokens: skipSpecialTokens)
    }

    func convertTokenToId(_ token: String) -> Int? {
        base.convertTokenToId(token)
    }

    func convertIdToToken(_ id: Int) -> String? {
        base.convertIdToToken(id)
    }

    var bosToken: String? { base.bosToken }
    var eosToken: String? { base.eosToken }
    var unknownToken: String? { base.unknownToken }

    func applyChatTemplate(
        messages: [[String: any Sendable]],
        tools: [[String: any Sendable]]?,
        additionalContext: [String: any Sendable]?
    ) throws -> [Int] {
        // 关键修复：原实现把 tools 硬编码为 nil，导致工具调用能力失效。
        // 现透传调用方传入的 tools。
        try base.applyChatTemplate(messages: messages, tools: tools, additionalContext: additionalContext)
    }
}

#endif

// MARK: - 运行时缓存（actor，线程安全）

#if canImport(MLXLLM) && canImport(MLXLMCommon) && canImport(MLXVLM) && canImport(Tokenizers) && !targetEnvironment(simulator)
/// 持有已加载的 ModelContainer，跨轮次复用，避免每轮重建模型。
private actor MLXRuntimeCache {
    static let shared = MLXRuntimeCache()

    private var heldContainer: ModelContainer?
    private var loadedPath: String?
    /// 当前容器是否以 VLM 工厂加载（含视觉塔）。用于决定带图轮次是否需「升级」。
    private var loadedAsVLM: Bool = false

    func isLoaded(path: String?) -> Bool {
        guard let path else { return false }
        return loadedPath == path && heldContainer != nil
    }

    func load(at url: URL, asVLM: Bool = false) async throws {
        // 复用条件：同路径已加载，且（本轮是文本请求，或已是 VLM 模式）→ 直接复用。
        // 语义：VLM 容器也能跑纯文本，故文本轮次不降级回 LLM，避免反复 reload；
        // 仅当「本轮带图但当前是文本容器」时才升级到 VLM（重新加载视觉塔）。
        if let heldContainer, loadedPath == url.path {
            if !asVLM || loadedAsVLM {
                return
            }
            // asVLM && !loadedAsVLM → 落到下方用 VLMModelFactory 重新加载（升级）
        }
        // 关键修复（解决真机启动 2 秒闪退的根因——jetsam OOM）：
        // MLX 评估模型时产生的临时 buffer cache 默认上限是 Metal 的
        // recommendedMaxWorkingSetSize()（在 iPhone 上通常有几 GB），加上数 GB 的模型权重，
        // wired memory 会瞬间暴涨超过 iOS 的 jetsam 限制 → 进程被系统直接终止（不是 Swift
        // 可 catch 的错误，是 SIGKILL），表现为「打开 app 过两秒闪退」。
        // MLX 官方文档（running-on-ios.md）明确要求 iOS 应用设置：
        //     MLX.Memory.cacheLimit = 20 * 1024 * 1024
        // 将 buffer cache 限制在 20MB，权重加载 + KV cache 仍在，但临时 buffer 受控，
        // 内存峰值大幅下降，不会触发 jetsam。此设置幂等，重复调用无副作用。
        Memory.cacheLimit = 20 * 1024 * 1024
        // 关键修复：在调用 MLX 工厂前先在本地对目录做关键文件预检，给上层更友好的错误信息。
        // MLX 内部用 `URL.relativePath` 拼 `for model '...'` 的错误前缀，若目录非法或残缺，
        // 它抛出的 `Error reading 'config.json' for model 'models/<id>'` 不可读。
        // 在此处预检 → 我们能抛「目录中缺少 config.json，请重新下载」之类的清晰引导。
        do {
            try Self.verifyLocalDirectory(url: url)
        } catch {
            throw AgentError.modelLoadFailed("MLX 模型加载失败：\(error.localizedDescription)")
        }
        do {
            // asVLM=true → 用 VLMModelFactory 加载（含视觉塔 + 视觉 processor）；
            // 否则用 LLMModelFactory（纯文本解码器，更轻量，预加载/文本轮次用）。
            let container: ModelContainer
            if asVLM {
                container = try await VLMModelFactory.shared.loadContainer(
                    from: url,
                    using: SwiftTransformersTokenizerLoader()
                )
            } else {
                container = try await LLMModelFactory.shared.loadContainer(
                    from: url,
                    using: SwiftTransformersTokenizerLoader()
                )
            }
            self.heldContainer = container
            self.loadedPath = url.path
            self.loadedAsVLM = asVLM
        } catch {
            throw AgentError.modelLoadFailed("MLX 模型加载失败：\(error.localizedDescription)")
        }
    }

    /// 校验目录内 MLX 必需的关键文件；任一缺失即抛清晰错误。
    /// 仅依赖 Foundation/FILE API，不会触发 MLX 内部读取，对性能几乎无影响。
    nonisolated private static func verifyLocalDirectory(url: URL) throws {
        let fm = FileManager.default
        guard fm.fileExists(atPath: url.path) else {
            throw NSError(domain: "MLXLocal", code: 1, userInfo: [NSLocalizedDescriptionKey:
                "权重目录不存在：\(url.path)。请重新下载该模型。"])
        }
        let config = url.appendingPathComponent("config.json")
        if !fm.fileExists(atPath: config.path) {
            throw NSError(domain: "MLXLocal", code: 2, userInfo: [NSLocalizedDescriptionKey:
                "目录下缺少 config.json（\(config.path)）。该模型文件不完整，请删除后重新下载。"])
        }
        let tokenizer = url.appendingPathComponent("tokenizer.json")
        let tokenizerConfig = url.appendingPathComponent("tokenizer_config.json")
        let tokenizerModel = url.appendingPathComponent("tokenizer.model")
        if !fm.fileExists(atPath: tokenizer.path)
            && !fm.fileExists(atPath: tokenizerConfig.path)
            && !fm.fileExists(atPath: tokenizerModel.path) {
            throw NSError(domain: "MLXLocal", code: 3, userInfo: [NSLocalizedDescriptionKey:
                "目录下缺少词元文件（tokenizer.json / tokenizer_config.json）。请重新下载该模型。"])
        }
        let contents = (try? fm.contentsOfDirectory(atPath: url.path)) ?? []
        if !contents.contains(where: { $0.hasSuffix(".safetensors") }) {
            throw NSError(domain: "MLXLocal", code: 4, userInfo: [NSLocalizedDescriptionKey:
                "目录下缺少模型权重（*.safetensors）。请重新下载该模型。"])
        }
    }

    func container() async throws -> ModelContainer {
        guard let heldContainer else { throw AgentError.modelNotReady }
        return heldContainer
    }
}
#else
// 未链接 mlx-swift 或模拟器：桩实现，保证工程可编译且不崩溃。
private actor MLXRuntimeCache {
    static let shared = MLXRuntimeCache()
    func isLoaded(path: String?) -> Bool { false }
    func load(at url: URL, asVLM: Bool = false) async throws {
        #if targetEnvironment(simulator)
        throw AgentError.engineUnavailable("iOS 模拟器不支持 MLX 推理（Metal GPU 限制）。请连接 iPhone 真机后重试。")
        #else
        throw AgentError.engineUnavailable(
            "MLX 本地引擎未启用：尚未链接 mlx-swift-lm 包。请在 Xcode 添加 ml-explore/mlx-swift-lm 与 huggingface/swift-transformers，并勾选 MLXLLM / MLXLMCommon / MLXVLM / Tokenizers 四个框架。"
        )
        #endif
    }
}
#endif

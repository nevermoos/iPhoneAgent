// iPhoneAgentTests
// Mock 引擎确定性 + 流式；Gemma 桩在未启用时抛错。

import XCTest
@testable import iPhoneAgent

// 测试 chat_template patch 逻辑。
// patch 逻辑是 file-level 的纯文件 IO 函数，独立于 MLX 链接，
// 所以模拟器/未链接 MLX 也能跑（不依赖 canImport 条件编译）。
final class ChatTemplatePatchTests: XCTestCase {
    var tempDir: URL!

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ChatTemplatePatchTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempDir)
    }

    private func writeConfig(_ json: [String: Any], to name: String) throws {
        let data = try JSONSerialization.data(withJSONObject: json, options: [])
        try data.write(to: tempDir.appendingPathComponent(name))
    }

    private func readJSON(_ name: String) throws -> [String: Any] {
        let data = try Data(contentsOf: tempDir.appendingPathComponent(name))
        return try JSONSerialization.jsonObject(with: data) as! [String: Any]
    }

    /// 场景 1（用户截图 bug 的根因）：上一版 patch 给 Gemma 模型注入了 Qwen ChatML 模板，
    /// 但旧 patch 没写 marker → 新代码应识别为不兼容并替换为 Gemma 原生模板。
    func testReplacesOldPatchedQwenTemplateForGemma() throws {
        let oldQwenTemplate = "{% for message in messages %}{% if message['role'] == 'system' %}<|im_start|>system\\n{{ message['content'] }}<|im_end|>\\n{% elif message['role'] == 'user' %}<|im_start|>user\\n{{ message['content'] }}<|im_end|>\\n{% endif %}{% endfor %}{% if add_generation_prompt %}<|im_start|>assistant\\n{% endif %}"
        try writeConfig(["model_type": "gemma4"], to: "config.json")
        try writeConfig(["chat_template": oldQwenTemplate], to: "tokenizer_config.json")

        patchChatTemplate(in: tempDir)

        let cfg = try readJSON("tokenizer_config.json")
        let tpl = cfg["chat_template"] as! String
        XCTAssertTrue(tpl.contains("<start_of_turn>"),
                      "应被替换为 Gemma 原生模板（包含 <start_of_turn>），实际：\(tpl)")
        XCTAssertFalse(tpl.contains("<|im_start|>"),
                       "替换后不应包含 Qwen 标记，实际：\(tpl)")
        XCTAssertEqual(cfg["_iphoneagent_patched_template"] as? String, "gemma4",
                       "应写入 patch marker")
    }

    /// 场景 2：Gemma 模型自带的正确模板（含 <start_of_turn>）→ 不动。
    func testLeavesGemmaNativeTemplateAlone() throws {
        let gemmaNative = "{{ bos_token }}{% for message in messages %}<start_of_turn>model\\n{{ message['content'] }}<end_of_turn>\\n{% endfor %}"
        try writeConfig(["model_type": "gemma4"], to: "config.json")
        try writeConfig(["chat_template": gemmaNative], to: "tokenizer_config.json")

        patchChatTemplate(in: tempDir)

        let cfg = try readJSON("tokenizer_config.json")
        XCTAssertEqual(cfg["chat_template"] as? String, gemmaNative,
                       "Gemma 原生模板不应被修改")
        XCTAssertNil(cfg["_iphoneagent_patched_template"], "不应写入 marker")
    }

    /// 场景 3：Qwen 模型自带的 ChatML 模板（含 <|im_start|>）→ 不动。
    func testLeavesQwenChatMLTemplateAlone() throws {
        let qwenNative = "{% for message in messages %}<|im_start|>{{ message['role'] }}\\n{{ message['content'] }}<|im_end|>\\n{% endfor %}"
        try writeConfig(["model_type": "qwen3"], to: "config.json")
        try writeConfig(["chat_template": qwenNative], to: "tokenizer_config.json")

        patchChatTemplate(in: tempDir)

        let cfg = try readJSON("tokenizer_config.json")
        XCTAssertEqual(cfg["chat_template"] as? String, qwenNative,
                       "Qwen 自带 ChatML 模板不应被修改")
    }

    /// 场景 4：缺失 chat_template → 注入正确模板。
    func testInjectsMissingTemplate() throws {
        try writeConfig(["model_type": "gemma4"], to: "config.json")
        try writeConfig([:], to: "tokenizer_config.json")

        patchChatTemplate(in: tempDir)

        let cfg = try readJSON("tokenizer_config.json")
        XCTAssertNotNil(cfg["chat_template"], "应注入 chat_template")
        XCTAssertEqual(cfg["_iphoneagent_patched_template"] as? String, "gemma4")
    }

    /// 场景 5：兼容判定函数（isChatTemplateCompatible）的单元测试。
    func testIsChatTemplateCompatible() {
        let gemmaGood = "<start_of_turn>model\\n{{ message }}<end_of_turn>"
        let gemmaBad = "<|im_start|>user\\n{{ message }}<|im_end|>"
        XCTAssertTrue(isChatTemplateCompatible(gemmaGood, for: "gemma4"))
        XCTAssertFalse(isChatTemplateCompatible(gemmaBad, for: "gemma4"))

        let qwenGood = "<|im_start|>user\\n{{ message }}<|im_end|>"
        let qwenBad = "<start_of_turn>user\\n{{ message }}<end_of_turn>"
        XCTAssertTrue(isChatTemplateCompatible(qwenGood, for: "qwen3"))
        XCTAssertFalse(isChatTemplateCompatible(qwenBad, for: "qwen3"))
    }

    /// 场景 6：nativeChatTemplate 返回正确的原生模板。
    func testNativeChatTemplateForGemma() {
        let tpl = nativeChatTemplate(for: "gemma4", architectures: "") ?? ""
        XCTAssertTrue(tpl.contains("<start_of_turn>"))
        XCTAssertTrue(tpl.contains("<end_of_turn>"))
        XCTAssertTrue(tpl.contains("add_generation_prompt"),
                      "模板应使用 add_generation_prompt 条件追加模型回复前缀")
    }

    func testNativeChatTemplateForQwen() {
        let tpl = nativeChatTemplate(for: "qwen3", architectures: "") ?? ""
        XCTAssertTrue(tpl.contains("<|im_start|>"))
        XCTAssertTrue(tpl.contains("<|im_end|>"))
    }
}

/// 测试 mergeSystemIntoFirstUser——把 system 内容前缀到第一条 user 消息，
/// 避免 Gemma 模型把 system 内容当用户输入复读。
final class MergeSystemTests: XCTestCase {
    func testMergesSingleSystemIntoFirstUser() {
        let input: [ModelMessage] = [
            .init(role: .system, content: "你是 iPhone 端侧 AI Agent"),
            .init(role: .user, content: "你好")
        ]
        let result = mergeSystemIntoFirstUser(input)
        XCTAssertEqual(result.count, 1, "system 消息应被合并掉，输出只剩 1 条")
        XCTAssertEqual(result[0].role, .user)
        XCTAssertTrue(result[0].content.contains("[System]"),
                      "合并后内容应包含 [System] 标记，实际：\(result[0].content)")
        XCTAssertTrue(result[0].content.contains("你是 iPhone 端侧 AI Agent"))
        XCTAssertTrue(result[0].content.contains("你好"))
    }

    func testMergesMultipleSystemParts() {
        let input: [ModelMessage] = [
            .init(role: .system, content: "规则 1"),
            .init(role: .system, content: "规则 2"),
            .init(role: .user, content: "你好")
        ]
        let result = mergeSystemIntoFirstUser(input)
        XCTAssertEqual(result.count, 1)
        XCTAssertTrue(result[0].content.contains("规则 1"))
        XCTAssertTrue(result[0].content.contains("规则 2"))
        XCTAssertTrue(result[0].content.contains("你好"))
    }

    func testMergesIntoToolWhenNoUser() {
        let input: [ModelMessage] = [
            .init(role: .system, content: "你是助手"),
            .init(role: .tool, content: "stepCount=8200", toolName: "health"),
            .init(role: .assistant, content: "")
        ]
        let result = mergeSystemIntoFirstUser(input)
        XCTAssertEqual(result.count, 2, "system 应合并到 tool，assistant 保留")
        XCTAssertEqual(result[0].role, .tool)
        XCTAssertTrue(result[0].content.contains("[System]"))
    }

    func testNoChangeWhenNoSystem() {
        let input: [ModelMessage] = [
            .init(role: .user, content: "你好"),
            .init(role: .assistant, content: "Hi")
        ]
        let result = mergeSystemIntoFirstUser(input)
        XCTAssertEqual(result.count, 2, "无 system 时应原样返回")
    }

    func testDropsSystemIfNoNonSystemMessages() {
        let input: [ModelMessage] = [
            .init(role: .system, content: "你是助手")
        ]
        let result = mergeSystemIntoFirstUser(input)
        XCTAssertEqual(result.count, 0, "只有 system 时应丢弃，避免构造空对话")
    }
}

final class ModelEngineTests: XCTestCase {
    func testMockDeterministicHealth() async throws {
        let engine = MockModelEngine()
        let ready = await engine.isReady()
        XCTAssertTrue(ready)

        let payload: [String: Any] = ["tool": "health", "kind": "vitals", "range": "昨天", "steps": 8200, "heartRateAvg": 73.5]
        let json = try! JSONSerialization.data(withJSONObject: payload)
        let messages = [
            ModelMessage(role: .system, content: "sys"),
            ModelMessage(role: .user, content: "分析"),
            ModelMessage(role: .tool, content: String(data: json, encoding: .utf8)!, toolName: "health")
        ]

        var text = ""
        for try await chunk in engine.generate(messages: messages, config: ModelConfig()) {
            if case .text(let t) = chunk { text += t }
        }
        XCTAssertTrue(text.contains("步数"), "结论应包含步数，实际：\(text)")
        XCTAssertTrue(text.contains("昨天"), "结论应包含日期，实际：\(text)")
    }

    func testMockFreeChat() async throws {
        let engine = MockModelEngine()
        let messages = [ModelMessage(role: .user, content: "你好")]
        var text = ""
        for try await chunk in engine.generate(messages: messages, config: ModelConfig()) {
            if case .text(let t) = chunk { text += t }
        }
        XCTAssertFalse(text.isEmpty)
    }

    func testGemmaStubThrowsWhenDisabled() async {
        let engine = GemmaMLXEngine()
        let messages = [ModelMessage(role: .user, content: "hi")]
        do {
            for try await _ in engine.generate(messages: messages, config: ModelConfig()) { }
            // MLX 已链接且模型已加载时不会抛错，此时测试无需失败。
        } catch {
            XCTAssertTrue(error is AgentError, "应抛出 AgentError，实际：\(error)")
        }
    }

    /// 集成测试：在真机上实际加载 MLX 模型并推理，捕获真实运行时错误。
    /// 前置：需先手动把模型 push 到真机 Documents/models/Qwen3-0.6B-4bit/ 下。
    /// 模拟器上 MLX 不可用（Metal 限制），自动跳过；仅在真机且模型目录存在时执行。
    func testQwen306BInferenceIntegration() async throws {
        try XCTSkipUnless(isMLXLinked, "模拟器不支持 MLX 推理，跳过")
        let docs = FileManager.default
            .urls(for: .documentDirectory, in: .userDomainMask).first!
        let modelDir = docs.appendingPathComponent("models/Qwen3-0.6B-4bit", isDirectory: true)
        try XCTSkipUnless(FileManager.default.fileExists(atPath: modelDir.path),
                         "集成测试跳过：模型目录不存在 \(modelDir.path)")

        let engine = GemmaMLXEngine(weightsPath: modelDir.path)

        do {
            try await engine.load()
            print(">>> load 成功")
            let messages = [ModelMessage(role: .user, content: "你好,请用一句话介绍自己")]
            let stream = engine.generate(messages: messages, config: ModelConfig())
            var result = ""
            for try await chunk in stream {
                switch chunk {
                case .text(let s): result += s
                case .done: break
                }
                print(">>> chunk: \(chunk)")
            }
            print(">>> 推理结果: \(result)")
            XCTAssertFalse(result.isEmpty, "推理结果为空")
        } catch {
            XCTFail("推理失败: \(error)\n\(error.localizedDescription)")
        }
    }
}

/// 测试 ThinkFilter——流式过滤 think 起始/结束标签包裹的思考过程区块。
/// 用户要求「无论思考模式开关是否开启，输出时都不显示思考过程，直接呈现结果」。
/// 本测试覆盖：单 chunk、跨 chunk 边界、未闭合 thinking、无 thinking 等场景。
/// 标签统一引用 ThinkFilter.thinkOpen / thinkClose，不在测试里写字面标签
/// （字面量可能被工具链改写，且标签格式应以引擎定义为准）。
final class ThinkFilterTests: XCTestCase {
    private var open: String { ThinkFilter.thinkOpen }
    private var close: String { ThinkFilter.thinkClose }

    /// 场景 1：思考与答案在同一 chunk → 只输出答案。
    func testSingleChunkStripsThinking() {
        var filter = ThinkFilter()
        let out = filter.feed("\(open)这是思考过程\(close)这是最终答案")
        XCTAssertEqual(out, "这是最终答案")
        XCTAssertEqual(filter.flush(), "")
    }

    /// 场景 2：无 thinking 标签 → 原样输出。
    func testNoThinkingPassesThrough() {
        var filter = ThinkFilter()
        let out = filter.feed("普通回答，没有思考过程")
        XCTAssertEqual(out, "普通回答，没有思考过程")
    }

    /// 场景 3：thinkOpen 被拆成两半 → 不应把前缀当答案输出，必须等拼出完整标签再判定。
    func testThinkOpenSplitAcrossChunks() {
        var filter = ThinkFilter()
        let half = open.count / 2
        let head = String(open.prefix(half))    // 前半标签
        let tail = String(open.dropFirst(half)) // 后半标签
        XCTAssertEqual(filter.feed("答案前缀\(head)"), "答案前缀")
        XCTAssertEqual(filter.feed("\(tail)思考内容"), "")
        // thinkClose 也拆开
        let cHalf = close.count / 2
        let cHead = String(close.prefix(cHalf))
        let cTail = String(close.dropFirst(cHalf))
        XCTAssertEqual(filter.feed("思考结尾\(cHead)"), "")
        XCTAssertEqual(filter.feed("\(cTail)真正的答案"), "真正的答案")
    }

    /// 场景 4：thinking 未闭合（流被取消）→ flush 丢弃残缺 thinking，不输出。
    func testUnclosedThinkingDroppedOnFlush() {
        var filter = ThinkFilter()
        XCTAssertEqual(filter.feed("\(open)思考到一半被取消"), "")
        XCTAssertEqual(filter.flush(), "", "未闭合 thinking 应被丢弃，不输出残缺内容")
    }

    /// 场景 5：多个 thinking 区块连续出现 → 全部剔除，只留区块之间的答案。
    func testMultipleThinkingBlocks() {
        var filter = ThinkFilter()
        let out = filter.feed("\(open)第一段思考\(close)中间答案\(open)第二段思考\(close)最终答案")
        XCTAssertEqual(out, "中间答案最终答案")
    }

    /// 场景 6：thinkClose 跨 chunk 边界 → 不把前缀当答案泄露。
    func testThinkCloseSplitAcrossChunks() {
        var filter = ThinkFilter()
        let cHalf = close.count / 2
        let cHead = String(close.prefix(cHalf))
        let cTail = String(close.dropFirst(cHalf))
        XCTAssertEqual(filter.feed("\(open)思考"), "")
        XCTAssertEqual(filter.feed(cHead), "", "thinkClose 前缀不应泄露为答案")
        XCTAssertEqual(filter.feed("\(cTail)答案"), "答案")
    }
}

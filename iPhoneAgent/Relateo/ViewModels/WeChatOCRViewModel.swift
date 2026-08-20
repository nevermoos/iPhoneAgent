import SwiftUI
import PhotosUI

/// 微信截图导入视图模型：选图后优先用**端侧 AI 多模态模型（VLM）**分析，
/// 提取昵称 / 备注 / 地区 / 签名；VLM 不可用时回退到本地 OCR + 版式解析。
@MainActor
final class WeChatOCRViewModel: ObservableObject {
    /// 识别状态。
    enum State: Equatable {
        case idle
        case recognizing
        case ready(WeChatProfileDraft, String)
        case failed
    }

    @Published var selectedItem: PhotosPickerItem?
    @Published var state: State = .idle
    @Published var errorMessage: String?

    /// 读取选中的截图，先用端侧多模态模型分析，失败则回退 OCR + 版式解析。
    func importSelectedImage(ocrService: OCRService) async {
        guard let item = selectedItem else { return }
        state = .recognizing
        do {
            // 注意：UIImage 不遵循 Transferable，PhotosPickerItem 只能直接取出 Data，
            // 再由其构造 UIImage。
            guard let data = try await item.loadTransferable(type: Data.self) else {
                throw RelateoError.ocrFailed
            }

            let result: (WeChatProfileDraft, String)
            if let vlm = try? await Self.analyzeWithLocalVLM(imageData: data) {
                result = vlm
            } else {
                // VLM 不可用（未下载多模态模型等）→ 回退本地 OCR。
                guard let uiImage = UIImage(data: data),
                      let cgImage = ImageUtils.cgImage(from: uiImage) else {
                    throw RelateoError.ocrFailed
                }
                let lines = try await ocrService.recognizeText(from: cgImage)
                let rawText = lines.map { $0.text }.joined(separator: "\n")
                result = (WeChatScreenshotParser.parse(lines), rawText)
            }
            state = .ready(result.0, result.1)
        } catch {
            errorMessage = (error as? RelateoError)?.errorDescription
                ?? RelateoError.ocrFailed.errorDescription
            state = .failed
        }
    }

    /// 重置，返回初始选择状态。
    func reset() {
        selectedItem = nil
        state = .idle
        errorMessage = nil
    }

    // MARK: - 端侧 VLM 分析

    /// 用当前启用的端侧多模态模型分析截图，返回 (草稿, 模型原始输出)。
    private static func analyzeWithLocalVLM(imageData: Data) async throws -> (WeChatProfileDraft, String) {
        let engine = AppEnvironment.shared.currentEngine
        // 保证引擎就绪（isReady 为 false 时先 load）。
        if !(await engine.isReady()) {
            try await engine.load()
        }
        let prompt = "这是一张微信好友主页截图。请提取其中的昵称、备注、地区、个性签名四项信息，" +
            "严格按如下 JSON 格式输出，缺失字段用 null，不要输出任何额外内容：" +
            "{\"nickname\":\"昵称\",\"remark\":\"备注\",\"region\":\"地区\",\"signature\":\"个性签名\"}"
        var text = ""
        for try await chunk in engine.generate(
            messages: [ModelMessage(role: .user, content: prompt, images: [imageData])],
            config: ModelConfig(maxTokens: 256, enableThinking: false)
        ) {
            if case .text(let s) = chunk { text += s }
        }
        return (parseVLMOutput(text), text)
    }

    /// 解析模型输出：优先提取 JSON，失败则启发式从文本提取字段。
    private static func parseVLMOutput(_ text: String) -> WeChatProfileDraft {
        var json = text
        if let start = json.firstIndex(of: "{"), let end = json.lastIndex(of: "}"), start < end {
            json = String(json[start...end])
        }
        if let data = json.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            return WeChatProfileDraft(
                nickname: (obj["nickname"] as? String)?.nonEmpty,
                remark: (obj["remark"] as? String)?.nonEmpty,
                region: (obj["region"] as? String)?.nonEmpty,
                signature: (obj["signature"] as? String)?.nonEmpty
            )
        }
        return extractFallback(from: text)
    }

    /// 启发式兜底：从模型输出的纯文本里按「字段：值」提取。
    private static func extractFallback(from text: String) -> WeChatProfileDraft {
        var nickname: String?
        var remark: String?
        var region: String?
        var signature: String?
        for raw in text.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }
            func value(_ prefixes: [String]) -> String? {
                for p in prefixes where line.hasPrefix(p) {
                    return String(line.dropFirst(p.count)).trimmingCharacters(in: .whitespaces).nonEmpty
                }
                return nil
            }
            if let v = value(["昵称：", "昵称:", "nickname:"]) { nickname = v }
            else if let v = value(["备注：", "备注:", "备注名：", "remark:"]) { remark = v }
            else if let v = value(["地区：", "地区:", "region:"]) { region = v }
            else if let v = value(["签名：", "签名:", "个性签名：", "signature:"]) { signature = v }
        }
        return WeChatProfileDraft(nickname: nickname, remark: remark, region: region, signature: signature)
    }
}

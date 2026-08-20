import SwiftUI
import PhotosUI

/// 微信截图 OCR 导入视图模型。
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

    /// 读取选中的截图并走 OCR + 版式解析。
    func importSelectedImage(ocrService: OCRService) async {
        guard let item = selectedItem else { return }
        state = .recognizing
        do {
            // 注意：UIImage 不遵循 Transferable，PhotosPickerItem 只能直接取出 Data，
            // 再由其构造 UIImage。
            guard let data = try await item.loadTransferable(type: Data.self),
                  let uiImage = UIImage(data: data),
                  let cgImage = ImageUtils.cgImage(from: uiImage) else {
                throw RelateoError.ocrFailed
            }
            let lines = try await ocrService.recognizeText(from: cgImage)
            let rawText = lines.map { $0.text }.joined(separator: "\n")
            let draft = WeChatScreenshotParser.parse(lines)
            state = .ready(draft, rawText)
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
}

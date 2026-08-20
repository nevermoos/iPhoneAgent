import Foundation
import CoreGraphics

/// 单行识别文本。
struct RecognizedTextLine: Hashable {
    /// 识别出的文本。
    let text: String
    /// 归一化包围盒（原点左下，0...1）。
    let boundingBox: CGRect
    /// 置信度（0...1）。
    let confidence: Float
}

/// 微信好友主页截图解析出的草稿。
struct WeChatProfileDraft: Hashable {
    let nickname: String?
    let remark: String?
    let region: String?
    let signature: String?
}

/// 文字识别（OCR）服务协议。
protocol OCRService: Sendable {
    /// 对单张图片做文字识别。
    func recognizeText(from image: CGImage) async throws -> [RecognizedTextLine]
}

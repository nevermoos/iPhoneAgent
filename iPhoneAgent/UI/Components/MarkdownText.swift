// iPhoneAgent · UI Layer
// 轻量 Markdown 渲染：基于 AttributedString，无需第三方依赖。
// 用于助手回复的气泡与英雄态说明文字。

import SwiftUI

struct MarkdownText: View {
    let markdown: String
    var font: Font
    var textColor: Color

    init(_ markdown: String, font: Font = .body, textColor: Color = .primary) {
        self.markdown = markdown
        self.font = font
        self.textColor = textColor
    }

    private var attributed: AttributedString {
        (try? AttributedString(markdown: markdown)) ?? AttributedString(stringLiteral: markdown)
    }

    var body: some View {
        Text(attributed)
            .font(font)
            .foregroundStyle(textColor)
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

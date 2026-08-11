// iPhoneAgent · UI Layer · Components
// 底部输入栏：多行文本框 + 发送按钮。

import SwiftUI

struct ComposerBar: View {
    @Binding var text: String
    let isProcessing: Bool
    let onSend: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            TextField("输入消息，如：分析我昨天的步数和心率", text: $text, axis: .vertical)
                .textFieldStyle(.roundedBorder)
                .disabled(isProcessing)
                .onSubmit { if canSend { onSend() } }

            Button(action: onSend) {
                Image(systemName: "arrow.up.circle.fill")
                    .font(.system(size: 28))
                    .foregroundStyle(canSend ? Theme.accent : Theme.textSecondary)
            }
            .disabled(!canSend)
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(Theme.background)
    }

    private var canSend: Bool {
        !isProcessing && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

// iPhoneAgent · UI Layer
// 输入条（设计稿 Composer）：单块白色圆角药丸（圆角 24 + 发丝边框 + 投影），
// 内含多行文本框与右侧圆形发送/停止按钮。

import SwiftUI

struct ComposerBar: View {
    @Binding var text: String
    var isProcessing: Bool
    var onSend: () -> Void
    var onStop: () -> Void

    private var canSend: Bool {
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isProcessing
    }

    var body: some View {
        HStack(spacing: 10) {
            TextField("问点什么，或分析你的健康、照片与位置…", text: $text, axis: .vertical)
                .font(Theme.fontBody)
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(1...5)
                .padding(.vertical, 11)
                .padding(.horizontal, 16)

            Button {
                isProcessing ? onStop() : onSend()
            } label: {
                Image(systemName: isProcessing ? "stop.fill" : "arrow.up")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .background(
                        isProcessing ? Theme.danger : Theme.accent,
                        in: Circle()
                    )
            }
            .disabled(!isProcessing && !canSend)
            .opacity(isProcessing || canSend ? 1 : 0.4)
        }
        .padding(6)
        .surfaceCard(radius: Theme.radiusLarge, elevation: .composer)
        .padding(.horizontal, Theme.spacing)
        .padding(.vertical, 10)
        .background(Theme.background)
    }
}

// iPhoneAgent · UI Layer
// 输入条：玻璃药丸 + 发送/停止 FAB。参考 Noema 的 ComposerTextEditor 交互。

import SwiftUI

struct ComposerBar: View {
    @Binding var text: String
    let isProcessing: Bool
    var onSend: () -> Void
    var onStop: (() -> Void)? = nil

    private var canSend: Bool {
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isProcessing
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .bottom, spacing: 8) {
                TextField("问点什么，或分析你的健康、照片与位置…", text: $text, axis: .vertical)
                    .padding(10)
                    .lineLimit(1...5)
                    .textFieldStyle(.plain)

                Button {
                    if isProcessing {
                        onStop?()
                    } else if canSend {
                        onSend()
                    }
                } label: {
                    Image(systemName: isProcessing ? "stop.circle.fill" : "arrow.up.circle.fill")
                        .font(.system(size: 30, weight: .semibold))
                        .foregroundStyle(
                            isProcessing
                                ? Theme.warning
                                : (canSend ? Theme.accent : Color.secondary.opacity(0.5))
                        )
                        .contentTransition(.symbolEffect(.replace))
                }
                .disabled(!isProcessing && !canSend)
                .animation(.easeInOut(duration: 0.2), value: isProcessing)
            }
            .padding(6)
            .glassPill(cornerRadius: Theme.radiusLarge)
        }
        .padding(.horizontal, Theme.spacing)
        .padding(.vertical, 8)
        .background(Theme.background)
    }
}

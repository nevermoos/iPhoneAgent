// iPhoneAgent · UI Layer
// 工具调用卡片：设计稿浅色卡片（圆角 18 + 发丝边框），左侧状态图标 + 文案。

import SwiftUI

struct ToolCallView: View {
    let info: ToolCallInfo

    private var isFinished: Bool {
        if case .done = info.status { return true }
        return false
    }

    private var statusColor: Color {
        switch info.status {
        case .running: return Theme.accent
        case .done: return Theme.success
        case .failed: return Theme.danger
        }
    }

    private var statusIcon: String {
        switch info.status {
        case .running: return "ellipsis"
        case .done: return "checkmark.circle.fill"
        case .failed: return "exclamationmark.circle.fill"
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            if case .running = info.status {
                ProgressView()
                    .progressViewStyle(.circular)
                    .scaleEffect(0.8)
                    .tint(Theme.accent)
            } else {
                Image(systemName: statusIcon)
                    .foregroundStyle(statusColor)
                    .font(.system(size: 16, weight: .medium))
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(Theme.fontCaption)
                    .foregroundStyle(Theme.textPrimary)
                if let detail = info.summary {
                    Text(detail)
                        .font(Theme.fontCaption)
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(
            Theme.bubbleAssistant,
            in: RoundedRectangle(cornerRadius: Theme.radiusBubble, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Theme.radiusBubble, style: .continuous)
                .stroke(Theme.hairline, lineWidth: 0.8)
        )
    }

    private var title: String {
        switch info.status {
        case .running: return info.toolName
        case .done: return info.toolName
        case .failed: return info.toolName
        }
    }
}

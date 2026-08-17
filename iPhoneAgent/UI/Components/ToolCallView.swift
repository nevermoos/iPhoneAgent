// iPhoneAgent · UI Layer · Components
// 工具调用中间态卡片（运行中 / 完成 / 失败）。

import SwiftUI

struct ToolCallView: View {
    let info: ToolCallInfo

    var body: some View {
        HStack(spacing: 8) {
            switch info.status {
            case .running:
                ProgressView().controlSize(.small)
                Text(info.summary ?? "正在处理…")
                    .font(Theme.fontCaption)
                    .foregroundStyle(Theme.textSecondary)
            case .done:
                Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.success)
                Text(info.summary ?? "完成")
                    .font(Theme.fontCaption)
                    .foregroundStyle(Theme.textSecondary)
            case .failed:
                Image(systemName: "exclamationmark.circle.fill").foregroundStyle(Theme.danger)
                Text(info.summary ?? "失败")
                    .font(Theme.fontCaption)
                    .foregroundStyle(Theme.danger)
            }
            Spacer(minLength: 0)
        }
        .padding(8)
        .background(
            Theme.bubbleAssistant,
            in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
        )
    }
}

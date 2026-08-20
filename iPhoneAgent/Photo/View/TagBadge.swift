import SwiftUI

/// 标签胶囊（场景标签 / 人脸数等），暗色卡片风格。
struct TagBadge: View {
    let text: String
    var accent: Bool = false

    var body: some View {
        Text(text)
            .font(.pm(12, weight: .medium))
            .foregroundStyle(accent ? Color.white : PMColor.textTertiary)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(
                accent ? PMColor.accent : PMColor.surface2,
                in: Capsule()
            )
    }
}

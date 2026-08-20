import SwiftUI

/// 人脉列表行。
struct PersonRowView: View {
    let person: Person
    /// Hero 转场匹配 ID（传 `person.id.uuidString` 时参与头像→详情 spring 形变）。
    var matchedID: String? = nil

    @Environment(\.heroNamespace) private var namespace

    var body: some View {
        HStack(spacing: Spacing.sm + 2) {
            AvatarView(data: person.avatarData, name: person.name, size: 48, matchedID: matchedID)
            VStack(alignment: .leading, spacing: 3) {
                Text(person.name)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Color.appTextPrimary)
                if let subtitle = subtitleText {
                    Text(subtitle)
                        .font(.system(size: 13))
                        .foregroundStyle(Color.appTextSecondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            Image(systemName: "chevron.right")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.appTextTertiary)
        }
        .padding(.horizontal, Spacing.sm)
        .padding(.vertical, Spacing.sm)
        .appCard()
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(person.name)，\(subtitleText ?? person.sourceType.displayName)")
    }

    /// 列表行副标题：优先「身份 · 地区」，其次备注 / 首个标签；与视觉稿单行灰色副标题一致。
    private var subtitleText: String? {
        var parts: [String] = []
        if let role = person.role?.nonEmpty { parts.append(role) }
        if let region = person.region?.nonEmpty { parts.append(region) }
        if !parts.isEmpty { return parts.joined(separator: " · ") }
        if let remark = person.remark?.nonEmpty { return remark }
        if let firstTag = person.tags.first { return firstTag.name }
        return nil
    }
}

#Preview {
    NavigationStack {
        List {
            PersonRowView(person: .preview())
                .listRowInsets(EdgeInsets())
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Color.appBackground)
        .modelContainer(.preview)
    }
}

import SwiftUI

/// 人脉网格视图：双列白卡（大头像 + 姓名 + 身份地区 + 标签胶囊），对应设计稿「最近添加」区。
struct PersonGridView: View {
    let people: [Person]
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    var body: some View {
        LazyVGrid(columns: gridColumns, spacing: Spacing.md) {
            ForEach(people, id: \.id) { person in
                NavigationLink(value: Route.personDetail(id: person.id)) {
                    PersonCardView(person: person, matchedID: person.id.uuidString)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.bottom, Spacing.xl)
    }

    /// 响应式列数：按设备档位自适应最小列宽（compact 偏窄、regular/iPad 偏宽）。
    private var gridColumns: [GridItem] {
        let tier = DeviceTier.current(scheme: horizontalSizeClass)
        return [GridItem(.adaptive(minimum: tier.gridMinimum), spacing: Spacing.md)]
    }
}

/// 单张人脉卡：头像 / 姓名 / 身份 · 地区 / 首个标签。
struct PersonCardView: View {
    let person: Person
    var matchedID: String? = nil

    /// 卡片主色：按首标签色，无标签按姓名哈希。
    private var accentColor: Color {
        if let first = person.tags.first {
            return Color(hex: first.colorHex)
        }
        return AvatarPalette.color(for: person.name)
    }

    /// 副标题：「身份 · 地区」，两者皆空则回退来源。
    private var subtitle: String {
        var parts: [String] = []
        if let role = person.role?.nonEmpty { parts.append(role) }
        if let region = person.region?.nonEmpty { parts.append(region) }
        if parts.isEmpty {
            return person.sourceType.displayName
        }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        VStack(spacing: Spacing.xs) {
            AvatarView(data: person.avatarData,
                       name: person.name,
                       size: 68,
                       matchedID: matchedID)
            Text(person.name)
                .font(.appHeadline)
                .foregroundStyle(Color.appTextPrimary)
                .lineLimit(1)
            Text(subtitle)
                .font(.appCaption)
                .foregroundStyle(Color.appTextSecondary)
                .lineLimit(1)

            if let firstTag = person.tags.first {
                Text(firstTag.name)
                    .font(.appCaption)
                    .foregroundStyle(accentColor)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 3)
                    .background(accentColor.opacity(0.12), in: Capsule())
            } else {
                Text(" ")
                    .font(.appCaption)
                    .padding(.vertical, 3)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, Spacing.lg)
        .padding(.horizontal, Spacing.sm)
        .background(Color.appSurface, in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
        .appShadow(.raised)
    }
}

#Preview {
    ScrollView {
        PersonGridView(people: [.preview()])
            .scrollContentBackground(.hidden)
    }
    .background(Color.appBackground)
    .modelContainer(.preview)
}

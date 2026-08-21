// iPhoneAgent · UI Layer
// 人脉搜索（被 PersonHomeView 顶栏搜索 icon 唤起）：浅色背景、顶栏返回 + 居中搜索框 +
// 实时过滤结果（白卡列表行）。空态与无结果态有不同提示。

import SwiftUI
import SwiftData

struct PersonSearchView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Person.updatedAt, order: .reverse) private var people: [Person]
    @State private var query: String = ""

    private var filtered: [Person] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if q.isEmpty { return [] }
        return people.filter {
            $0.name.localizedCaseInsensitiveContains(q)
                || ($0.role?.localizedCaseInsensitiveContains(q) ?? false)
                || ($0.remark?.localizedCaseInsensitiveContains(q) ?? false)
                || ($0.tags.contains { $0.name.localizedCaseInsensitiveContains(q) })
        }
    }

    var body: some View {
        FullScreenContainer {
            VStack(spacing: 0) {
                topBar
                searchField
                if query.isEmpty {
                    hintState
                } else if filtered.isEmpty {
                    emptyState
                } else {
                    resultsList
                }
            }
        }
        .navigationBarBackButtonHidden(true)
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
    }

    private var topBar: some View {
        HStack {
            Button {
                dismiss()
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .frame(width: 40, height: 40)
                    .background(Theme.surface, in: Circle())
                    .overlay(Circle().stroke(Theme.hairline, lineWidth: 0.8))
            }
            Spacer()
            Text("搜索人脉")
                .font(Theme.fontHeadline)
                .foregroundStyle(Theme.textPrimary)
            Spacer()
            // 占位让标题居中
            Color.clear.frame(width: 40, height: 40)
        }
        .padding(.horizontal, Theme.spacing)
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(Theme.textSecondary)
            TextField("搜索姓名、备注或标签", text: $query)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(Theme.textTertiary)
                }
                .buttonStyle(.plain)
            }
        }
        .font(.system(size: 15))
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(Theme.hairline, lineWidth: 0.8)
        )
        .padding(.horizontal, Theme.spacing)
        .padding(.top, 8)
        .padding(.bottom, 12)
    }

    private var hintState: some View {
        VStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 28, weight: .medium))
                .foregroundStyle(Theme.textSecondary)
            Text("输入关键词开始搜索")
                .font(Theme.fontBody)
                .foregroundStyle(Theme.textPrimary)
            Text("可按姓名、身份、标签搜索。")
                .font(Theme.fontCaption)
                .foregroundStyle(Theme.textSecondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var emptyState: some View {
        VStack(spacing: 6) {
            Image(systemName: "person.crop.circle.badge.xmark")
                .font(.system(size: 28, weight: .medium))
                .foregroundStyle(Theme.textSecondary)
            Text("没有匹配的人脉")
                .font(Theme.fontBody)
                .foregroundStyle(Theme.textPrimary)
            Text("换个关键词试试")
                .font(Theme.fontCaption)
                .foregroundStyle(Theme.textSecondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var resultsList: some View {
        ScrollView {
            LazyVStack(spacing: 8) {
                ForEach(filtered, id: \.id) { person in
                    NavigationLink(value: Route.personDetail(id: person.id)) {
                        SearchResultRow(person: person)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, Theme.spacing)
        }
    }
}

private struct SearchResultRow: View {
    let person: Person

    var body: some View {
        HStack(spacing: 12) {
            avatar
            VStack(alignment: .leading, spacing: 3) {
                Text(person.name)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                Text(subtitle)
                    .font(Theme.fontCaption)
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
        }
        .padding(14)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Theme.hairline, lineWidth: 0.8)
        )
    }

    @ViewBuilder
    private var avatar: some View {
        if let data = person.avatarData, let ui = UIImage(data: data) {
            Image(uiImage: ui)
                .resizable()
                .scaledToFill()
                .frame(width: 40, height: 40)
                .clipShape(Circle())
        } else {
            Circle()
                .fill(AvatarPalette.color(for: person.name).gradient)
                .frame(width: 40, height: 40)
                .overlay(
                    Text(String(person.name.first ?? "?"))
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.white)
                )
        }
    }

    private var subtitle: String {
        var parts: [String] = []
        if let role = person.role?.nonEmpty { parts.append(role) }
        if let region = person.region?.nonEmpty { parts.append(region) }
        if parts.isEmpty { return "联系人 · \(person.images.count) 张合影" }
        return "\(parts.joined(separator: " · ")) · \(person.images.count) 张合影"
    }
}

#Preview {
    NavigationStack {
        PersonSearchView()
            .modelContainer(.preview)
    }
}

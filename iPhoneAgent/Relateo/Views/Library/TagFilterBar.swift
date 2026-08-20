import SwiftUI

/// 标签筛选条（横向滚动）。
struct TagFilterBar: View {
    let tags: [Tag]
    @Binding var selectedTag: Tag?

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Spacing.xs) {
                filterChip(title: "全部", isSelected: selectedTag == nil) {
                    selectedTag = nil
                }
                ForEach(tags, id: \.id) { tag in
                    filterChip(title: tag.name, isSelected: selectedTag?.id == tag.id) {
                        selectedTag = (selectedTag?.id == tag.id) ? nil : tag
                    }
                }
            }
            .padding(.vertical, Spacing.xs)
        }
    }

    private func filterChip(title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 14, weight: isSelected ? .semibold : .medium))
                .foregroundStyle(isSelected ? Color.appPrimary : Color.appTextSecondary)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(
                    isSelected ? Color.appPrimary.opacity(0.12) : Color.clear,
                    in: Capsule()
                )
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

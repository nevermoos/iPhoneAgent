import SwiftUI

/// 合并人物：从候选列表中选择一个目标人物，将当前人物并入。
/// 复用调用方已有的 PersonClusterViewModel（避免在内层重新创建 VM 引起的列表为空问题）。
struct MergeSheet: View {
    let source: PersonClusterValue
    let candidates: [PersonClusterValue]
    let vm: PersonClusterViewModel
    let onMerge: (PersonClusterValue) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    private var filtered: [PersonClusterValue] {
        guard !query.isEmpty else { return candidates }
        return candidates.filter {
            ($0.displayName ?? "").localizedCaseInsensitiveContains(query)
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(PMColor.textSecondary)
                    TextField("搜索人物", text: $query)
                        .foregroundStyle(PMColor.textPrimary)
                    if !query.isEmpty {
                        Button { query = "" } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(PMColor.textSecondary)
                        }
                    }
                }
                .font(.pm(14))
                .padding(10)
                .background(PMColor.surface)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .padding(.horizontal, 16)
                .padding(.top, 12)

                if filtered.isEmpty {
                    Spacer()
                    EmptyStateView(
                        icon: "person.2.fill",
                        title: "没有可合并的人物",
                        message: "暂无其他人物可以合并到「\(source.displayName ?? "未命名人物")」。"
                    )
                    Spacer()
                } else {
                    ScrollView {
                        VStack(spacing: 10) {
                            ForEach(filtered) { target in
                                Button {
                                    onMerge(target)
                                    dismiss()
                                } label: {
                                    HStack(spacing: 12) {
                                        PersonFaceImage(localID: target.representativeLocalIdentifier, vm: vm)
                                            .frame(width: 44, height: 44)
                                            .clipShape(Circle())
                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(target.displayName ?? "未命名人物")
                                                .font(.pm(15, weight: .semibold))
                                                .foregroundStyle(PMColor.textPrimary)
                                            Text("\(target.memberCount) 张")
                                                .font(.pm(13, weight: .regular))
                                                .foregroundStyle(PMColor.textSecondary)
                                        }
                                        Spacer()
                                        Image(systemName: "chevron.right")
                                            .font(.system(size: 13, weight: .semibold))
                                            .foregroundStyle(PMColor.textSecondary)
                                    }
                                    .padding(12)
                                    .background(PMColor.surface)
                                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                                            .stroke(PMColor.divider, lineWidth: 1)
                                    )
                                }
                                .buttonStyle(.plain)
                                .padding(.horizontal, 16)
                            }
                        }
                        .padding(.vertical, 12)
                    }
                }
            }
            .background(PMColor.background)
            .navigationTitle("合并到")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}

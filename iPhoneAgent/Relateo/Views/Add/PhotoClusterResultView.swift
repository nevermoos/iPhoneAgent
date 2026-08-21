import SwiftUI
import SwiftData
import UIKit

/// 聚类结果页：为每簇人脸选择「整组建卡」或「并入已有联系人」，确认后批量导入。
///
/// 对应设计稿「聚类结果」：
/// - 顶部「聚类结果」标题 + 「全部选中」按钮 + 副标题「从 N 张照片中识别 M 组人脸」；
/// - 每簇卡片：堆叠头像 + 选择圈 + 「可能是 X」+「N 张相似人脸 · 来源」+ 缩略图行 + 两枚操作按钮；
/// - 底部固定栏：已选统计 + 「确认导入」主按钮。
struct PhotoClusterResultView: View {
    let clusters: [FaceCluster]
    @Binding var path: NavigationPath

    @Environment(\.modelContext) private var modelContext
    @Query private var allPeople: [Person]
    @State private var names: [UUID: String]
    @State private var selected: Set<UUID>
    @State private var errorMessage: String?
    /// 当前正在选择「并入」目标的簇 id。
    @State private var mergingClusterId: UUID?

    init(clusters: [FaceCluster], path: Binding<NavigationPath>) {
        self.clusters = clusters
        _path = path
        var initialNames: [UUID: String] = [:]
        var initialSelected: Set<UUID> = []
        for (index, cluster) in clusters.enumerated() {
            // 已有 AI 命名则用之；否则留空，展示「未命名 #N」占位。
            initialNames[cluster.clusterId] = cluster.assignedPersonName ?? ""
            // 默认全选，便于一键导入。
            if !clusters.isEmpty {
                _ = initialSelected.insert(cluster.clusterId)
            }
            _ = index
        }
        _names = State(initialValue: initialNames)
        _selected = State(initialValue: initialSelected)
    }

    var body: some View {
        FullScreenContainer(content: {
            ScrollView {
                VStack(spacing: Spacing.md) {
                    ForEach(clusters, id: \.clusterId) { cluster in
                        clusterCard(cluster)
                    }
                }
                .padding(.bottom, 120)
            }
            .scrollContentBackground(.hidden)
        }, background: .custom(Color.appSurface), horizontalPadding: nil)
        .immersiveToolbar()
        .navigationTitle("聚类结果")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(isAllSelected ? "取消全选" : "全部选中") {
                    Haptics.selection()
                    if isAllSelected {
                        selected.removeAll()
                    } else {
                        selected = Set(clusters.map { $0.clusterId })
                    }
                }
                .font(.appSubhead)
            }
        }
        .relateoErrorAlert(message: $errorMessage)
        .safeAreaInset(edge: .bottom) {
            bottomBar
        }
        .sheet(item: Binding(
            get: { mergingClusterId.map(ClusterIdentifier.init) },
            set: { mergingClusterId = $0?.id }
        )) { wrapper in
            mergePicker(clusterId: wrapper.id)
        }
    }

    private var isAllSelected: Bool {
        !clusters.isEmpty && selected.count == clusters.count
    }

    // MARK: - 簇卡

    private func clusterCard(_ cluster: FaceCluster) -> some View {
        let isSelected = selected.contains(cluster.clusterId)
        return VStack(alignment: .leading, spacing: Spacing.sm) {
            // 顶部：堆叠头像 + 名称 + 选择圈
            HStack(alignment: .top, spacing: Spacing.sm) {
                stackedThumbnails(cluster)
                VStack(alignment: .leading, spacing: 2) {
                    Text(suggestedName(for: cluster))
                        .font(.appHeadline)
                        .foregroundStyle(Color.appTextPrimary)
                    Text("\(cluster.memberAssetIdentifiers.count) 张相似人脸 · 来自相册")
                        .font(.appCaption)
                        .foregroundStyle(Color.appTextSecondary)
                }
                Spacer()
                Button {
                    Haptics.impact(.light)
                    if isSelected {
                        selected.remove(cluster.clusterId)
                    } else {
                        selected.insert(cluster.clusterId)
                    }
                } label: {
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 24, weight: .semibold))
                        .foregroundStyle(isSelected ? Color.appPrimary : Color.appTextTertiary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isSelected ? "已选中" : "未选中")
            }

            // 缩略图行（代表头像 + 计数块）
            thumbnailRow(cluster)

            // 操作按钮
            HStack(spacing: Spacing.sm) {
                Button {
                    Haptics.impact(.light)
                    selected.insert(cluster.clusterId)
                    commitCluster(cluster)
                } label: {
                    Text("整组建卡")
                        .font(.appSubhead.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 38)
                        .background(RoundedRectangle(cornerRadius: Radius.md).fill(Color.appPrimary))
                }
                .buttonStyle(.plain)

                Button {
                    Haptics.impact(.light)
                    mergingClusterId = cluster.clusterId
                } label: {
                    Text("并入已有联系人")
                        .font(.appSubhead)
                        .foregroundStyle(Color.appPrimary)
                        .frame(height: 38)
                        .padding(.horizontal, Spacing.sm)
                        .background(RoundedRectangle(cornerRadius: Radius.md).stroke(Color.appPrimary.opacity(0.4), lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(Spacing.md)
        .background(RoundedRectangle(cornerRadius: Radius.lg, style: .continuous).fill(Color.appSurface))
        .appShadow(.floating)
        .overlay(
            RoundedRectangle(cornerRadius: Radius.lg, style: .continuous)
                .strokeBorder(isSelected ? Color.appPrimary.opacity(0.3) : .clear, lineWidth: 1)
        )
    }

    /// 顶部堆叠头像（最多 3 张，第 3 张叠加 +N）。
    private func stackedThumbnails(_ cluster: FaceCluster) -> some View {
        let total = cluster.memberAssetIdentifiers.count
        return ZStack {
            // 三层堆叠：用代表头像复用，叠加效果即可（视觉占位）。
            ForEach(0..<min(3, max(1, total)), id: \.self) { index in
                thumbImage(cluster.representativeImageData)
                    .frame(width: 36, height: 36)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(.white, lineWidth: 2))
                    .offset(x: CGFloat(index) * 10, y: 0)
            }
        }
        .frame(width: 56, height: 36, alignment: .leading)
    }

    /// 缩略图行：1 张代表 + 「+N 张」块。
    private func thumbnailRow(_ cluster: FaceCluster) -> some View {
        let total = cluster.memberAssetIdentifiers.count
        return HStack(spacing: Spacing.xs) {
            thumbImage(cluster.representativeImageData)
                .frame(width: 64, height: 64)
                .clipShape(RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
            if total > 1 {
                ZStack {
                    RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                        .fill(Color.fillSecondary)
                    VStack(spacing: 0) {
                        Text("+\(total - 1)")
                            .font(.appHeadline)
                            .foregroundStyle(Color.appTextPrimary)
                    }
                }
                .frame(width: 64, height: 64)
            }
            Spacer()
        }
    }

    @ViewBuilder
    private func thumbImage(_ data: Data) -> some View {
        if let ui = UIImage(data: data) {
            Image(uiImage: ui)
                .resizable()
                .scaledToFill()
        } else {
            Color.appSeparator
        }
    }

    /// 卡片标题：用户已命名则「可能是 X」；否则「未命名 #N」。
    private func suggestedName(for cluster: FaceCluster) -> String {
        let typed = names[cluster.clusterId]?.trimmed ?? ""
        if !typed.isEmpty { return "可能是 \(typed)" }
        let index = clusters.firstIndex(where: { $0.clusterId == cluster.clusterId }) ?? 0
        return "未命名 #\(index + 1)"
    }

    // MARK: - 底部栏

    private var bottomBar: some View {
        HStack(spacing: Spacing.md) {
            VStack(alignment: .leading, spacing: 0) {
                Text("已选 \(selected.count) 组")
                    .font(.appHeadline)
                    .foregroundStyle(Color.appTextPrimary)
                Text("\(totalMemberCount) 位联系人")
                    .font(.appCaption)
                    .foregroundStyle(Color.appTextSecondary)
            }
            Spacer()
            Button {
                commitAll()
            } label: {
                Text("确认导入")
                    .font(.appHeadline)
                    .foregroundStyle(.white)
                    .padding(.horizontal, Spacing.xl)
                    .frame(minHeight: 48)
                    .background(RoundedRectangle(cornerRadius: Radius.md).fill(Color.appPrimary.gradient))
            }
            .buttonStyle(.plain)
            .disabled(selected.isEmpty)
        }
        .padding(.horizontal, Spacing.md)
        .padding(.vertical, Spacing.sm)
        .background(Color.appSurface)
        .overlay(
            Rectangle()
                .fill(Color.appSeparator)
                .frame(height: 0.5)
                .frame(maxHeight: .infinity, alignment: .top)
        )
    }

    private var totalMemberCount: Int {
        clusters.filter { selected.contains($0.clusterId) }
            .reduce(0) { $0 + $1.memberAssetIdentifiers.count }
    }

    // MARK: - 并入已有联系人

    private func mergePicker(clusterId: UUID) -> some View {
        NavigationStack {
            List(allPeople, id: \.id) { person in
                Button {
                    Haptics.selection()
                    mergeInto(person, clusterId: clusterId)
                    mergingClusterId = nil
                } label: {
                    HStack(spacing: Spacing.sm) {
                        AvatarView(data: person.avatarData, name: person.name, size: 40)
                        Text(person.name)
                            .foregroundStyle(Color.appTextPrimary)
                        Spacer()
                    }
                }
                .buttonStyle(.plain)
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .navigationTitle("并入已有联系人")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { mergingClusterId = nil }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func mergeInto(_ person: Person, clusterId: UUID) {
        guard let cluster = clusters.first(where: { $0.clusterId == clusterId }) else { return }
        if person.avatarData == nil {
            person.avatarData = cluster.representativeImageData
        }
        let image = PersonImage(imageData: cluster.representativeImageData)
        person.images.append(image)
        person.touch()
        try? modelContext.save()
        Haptics.notify(.success)
    }

    // MARK: - 提交导入

    /// 单组建卡：将该簇写入新的人脉。
    private func commitCluster(_ cluster: FaceCluster) {
        let typedName = names[cluster.clusterId]?.trimmed.nonEmpty
        let name = typedName ?? {
            let index = clusters.firstIndex(where: { $0.clusterId == cluster.clusterId }) ?? 0
            return "未命名 #\(index + 1)"
        }()
        let person = Person(name: name,
                            avatarData: cluster.representativeImageData,
                            sourceType: .photo)
        let meta = SourceMeta(sourceType: .photo,
                              sourceIdentifier: cluster.memberAssetIdentifiers.first,
                              importedAt: Date(),
                              rawText: nil)
        person.sourceMeta = meta
        let image = PersonImage(imageData: cluster.representativeImageData)
        person.images.append(image)
        modelContext.insert(person)
        try? modelContext.save()
        Haptics.notify(.success)
    }

    /// 批量导入所有选中的簇（未命名的用「未命名 #N」）。
    private func commitAll() {
        for cluster in clusters where selected.contains(cluster.clusterId) {
            commitCluster(cluster)
        }
        Haptics.notify(.success)
        path = NavigationPath()
    }
}

/// 包装 clusterId 用于 sheet(item:)。
private struct ClusterIdentifier: Identifiable {
    let id: UUID
}

#Preview {
    NavigationStack {
        PhotoClusterResultView(clusters: [],
                               path: .constant(NavigationPath()))
            .modelContainer(.preview)
    }
}

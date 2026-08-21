import SwiftUI
import Photos

/// 相似 / 重复清理：按组展示重复照片，自动建议保留一张，可勾选后批量清理。
struct DuplicateCleanupView: View {
    @StateObject private var vm = DuplicateCleanupViewModel(
        duplicateRepo: AppContainer.shared.duplicateRepo,
        photoLibrary: PhotoLibraryManager.shared
    )
    @State private var selectedGroupIDs: Set<String> = []
    @State private var confirmDelete = false

    private var removableCount: Int {
        vm.groups
            .filter { selectedGroupIDs.contains($0.groupID) }
            .reduce(0) { $0 + max(0, $1.memberLocalIdentifiers.count - 1) }
    }

    var body: some View {
        VStack(spacing: 0) {
            PMSubPageBar(title: "相似 / 重复")

            if vm.isLoading {
                Spacer()
                ProgressView("正在扫描重复照片…").tint(PMColor.textSecondary)
                Spacer()
            } else if vm.groups.isEmpty {
                Spacer()
                EmptyStateView(
                    icon: "rectangle.on.rectangle",
                    title: "没有重复照片",
                    message: "暂未发现相似的照片组，继续保持整洁。"
                )
                Spacer()
            } else {
                ScrollView {
                    VStack(spacing: 14) {
                        PMPageHeader("相似 / 重复",
                                     subtitle: "\(vm.groups.count) 组 · 已自动建议每组保留 1 张")
                            .padding(.horizontal, 0)

                        VStack(spacing: 12) {
                            ForEach(Array(vm.groups.enumerated()), id: \.element.groupID) { index, group in
                                groupCard(group, index: index + 1)
                            }
                        }
                        .padding(.horizontal, 16)
                    }
                    .padding(.vertical, 8)
                }

                if removableCount > 0 {
                    PMPrimaryButton(title: "清理选中 (\(removableCount))") {
                        confirmDelete = true
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 8)
                }
            }
        }
        .background(PMColor.background)
        .navigationBarHidden(true)
        .toolbar(.hidden, for: .tabBar)
        .task { await load() }
        .alert("确认清理", isPresented: $confirmDelete) {
            Button("取消", role: .cancel) {}
            Button("清理", role: .destructive) {
                Task { await deleteSelected() }
            }
        } message: {
            Text("将永久删除选中的 \(removableCount) 张重复照片（每组保留建议的那张），此操作不可撤销。")
        }
    }

    private func groupCard(_ group: DuplicateGroupValue, index: Int) -> some View {
        let selected = selectedGroupIDs.contains(group.groupID)
        let assets = group.memberLocalIdentifiers.compactMap { id in
            PhotoLibraryManager.shared.fetchAsset(localIdentifier: id)
        }
        let keepID = group.suggestedKeepLocalIdentifier
        return Button {
            if selected { selectedGroupIDs.remove(group.groupID) }
            else { selectedGroupIDs.insert(group.groupID) }
        } label: {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("组 \(index) · \(group.memberLocalIdentifiers.count) 张相似")
                        .font(.pm(15, weight: .semibold))
                        .foregroundStyle(PMColor.textPrimary)
                    Spacer()
                    Text("保留 1 张")
                        .font(.pm(13, weight: .medium))
                        .foregroundStyle(PMColor.success)
                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 20, weight: .medium))
                        .foregroundStyle(selected ? PMColor.accent : PMColor.textSecondary)
                }

                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 6) {
                    ForEach(assets, id: \.localIdentifier) { asset in
                        let isKeep = (asset.localIdentifier == keepID)
                        PhotoThumbnail(asset: asset, size: 120)
                            .frame(width: 76, height: 76)
                            .clipped()
                            .overlay(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .stroke(isKeep ? PMColor.success : Color.clear, lineWidth: 2)
                            )
                            .overlay(alignment: .bottomLeading) {
                                if isKeep {
                                    Text("保留")
                                        .font(.pm(10, weight: .semibold))
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(PMColor.success, in: Capsule())
                                        .padding(4)
                                }
                            }
                    }
                }

                if keepID != nil {
                    HStack(spacing: 4) {
                        Image(systemName: "checkmark.seal.fill")
                            .font(.system(size: 11, weight: .medium))
                        Text("已建议保留绿标的一张")
                            .font(.pm(11, weight: .regular))
                    }
                    .foregroundStyle(PMColor.success)
                }
            }
            .padding(16)
            .background(PMColor.surface)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(selected ? PMColor.accent : PMColor.divider, lineWidth: selected ? 1.5 : 1)
            )
        }
        .buttonStyle(.plain)
    }

    private func load() async {
        await vm.reload()
        selectedGroupIDs = Set(vm.groups.map { $0.groupID })
    }

    private func deleteSelected() async {
        let targets = vm.groups.filter { selectedGroupIDs.contains($0.groupID) }
        for group in targets {
            let removable = group.memberLocalIdentifiers.filter { $0 != group.suggestedKeepLocalIdentifier }
            guard !removable.isEmpty else { continue }
            await vm.deletePhotos(removable)
        }
        selectedGroupIDs.removeAll()
        await vm.reload()
        selectedGroupIDs = Set(vm.groups.map { $0.groupID })
    }
}

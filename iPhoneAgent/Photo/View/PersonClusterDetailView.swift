import SwiftUI
import Photos

/// 人物组详情：资料卡片（头像 / 名称 / 操作） + 组内照片网格。
struct PersonClusterDetailView: View {
    let cluster: PersonClusterValue

    @StateObject private var vm = PersonClusterViewModel(
        personRepo: AppContainer.shared.personRepo,
        photoLibrary: PhotoLibraryManager.shared
    )
    @State private var members: [String] = []
    @State private var renameTarget: PersonClusterValue?
    @State private var mergeTarget: PersonClusterValue?
    @State private var renameText = ""
    @State private var confirmPin = false
    @State private var showError = false
    @State private var errorMessage = ""

    @Environment(\.dismiss) private var dismiss

    private let columns = [
        GridItem(.flexible(), spacing: 2),
        GridItem(.flexible(), spacing: 2),
        GridItem(.flexible(), spacing: 2)
    ]

    var body: some View {
        VStack(spacing: 0) {
            PMSubPageBar(title: cluster.displayName ?? "人物") {
                Menu {
                    Button {
                        renameText = cluster.displayName ?? ""
                        renameTarget = cluster
                    } label: { Label("重命名", systemImage: "pencil") }
                    Button {
                        mergeTarget = cluster
                    } label: { Label("合并", systemImage: "rectangle.merge") }
                    Button {
                        confirmPin = true
                    } label: {
                        Label(cluster.isPinned ? "取消置顶" : "置顶",
                              systemImage: cluster.isPinned ? "star.slash" : "star")
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(PMColor.textPrimary)
                        .frame(width: 30, height: 30)
                }
            }

            ScrollView {
                VStack(spacing: 22) {
                    profileCard

                    if members.isEmpty {
                        EmptyStateView(
                            icon: "photo.on.rectangle.angled",
                            title: "暂无照片",
                            message: "该人物下还没有归入的照片。"
                        )
                        .padding(.top, 40)
                    } else {
                        VStack(spacing: 8) {
                            HStack {
                                Text("\(members.count) 张照片")
                                    .font(.pm(13, weight: .regular))
                                    .foregroundStyle(PMColor.textSecondary)
                                Spacer()
                            }
                            .padding(.horizontal, 16)

                            LazyVGrid(columns: columns, spacing: 2) {
                                ForEach(members, id: \.self) { localID in
                                    NavigationLink(value: PhotoDestination(localIdentifier: localID)) {
                                        MemberThumbnail(localID: localID, vm: vm)
                                            .frame(width: 124, height: 124)
                                            .clipped()
                                            .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.horizontal, 2)
                        }
                    }
                }
                .padding(.vertical, 8)
            }
        }
        .background(PMColor.background)
        .navigationBarHidden(true)
        .toolbar(.hidden, for: .tabBar)
        .navigationDestination(for: PhotoDestination.self) { dest in
            if let asset = PhotoLibraryManager.shared.fetchAsset(localIdentifier: dest.localIdentifier) {
                PhotoDetailView(asset: asset)
                    .toolbar(.hidden, for: .tabBar)
            }
        }
        .task {
            await vm.reload()
            members = await vm.memberLocalIdentifiers(for: cluster.clusterID)
        }
        .alert("出错了", isPresented: $showError) {
            Button("好", role: .cancel) {}
        } message: { Text(errorMessage) }
        .alert(cluster.isPinned ? "取消置顶？" : "置顶该人物？", isPresented: $confirmPin) {
            Button("取消", role: .cancel) {}
            Button(cluster.isPinned ? "取消置顶" : "置顶") {
                Task { await vm.togglePin(cluster) }
            }
        }
        .sheet(item: $renameTarget) { c in
            renameSheet(c)
        }
        .sheet(item: $mergeTarget) { c in
            MergeSheet(
                source: c,
                candidates: vm.clusters.filter { $0.clusterID != c.clusterID },
                vm: vm
            ) { target in
                Task { await vm.merge(c, into: target) }
            }
        }
    }

    private var profileCard: some View {
        VStack(spacing: 16) {
            // 人脸裁切头像（与人脉聚类同款视觉）。
            PersonFaceCropImage(cluster: cluster, vm: vm)
                .frame(width: 96, height: 96)
                .clipShape(Circle())
                .overlay(Circle().stroke(PMColor.textSecondary.opacity(0.4), lineWidth: 1))

            VStack(spacing: 4) {
                Text(cluster.displayName ?? "未命名人物")
                    .font(.pm(20, weight: .bold))
                    .foregroundStyle(PMColor.textPrimary)
                Text("\(cluster.memberCount) 张照片")
                    .font(.pm(13, weight: .regular))
                    .foregroundStyle(PMColor.textSecondary)
            }

            HStack(spacing: 10) {
                actionPill("重命名") {
                    renameText = cluster.displayName ?? ""
                    renameTarget = cluster
                }
                actionPill("合并") {
                    mergeTarget = cluster
                }
                actionPill(cluster.isPinned ? "已置顶" : "置顶") {
                    confirmPin = true
                }
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity)
        .background(PMColor.surface)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
            .stroke(PMColor.divider, lineWidth: 1))
        .padding(.horizontal, 20)
    }

    /// 人物资料卡下方的操作胶囊（仅文字，无图标，对应视觉稿的 pill 样式）。
    private func actionPill(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.pm(13, weight: .medium))
                .foregroundStyle(PMColor.textPrimary)
                .frame(maxWidth: .infinity)
                .frame(height: 38)
                .background(PMColor.surface2)
                .clipShape(Capsule())
        }
    }

    private func renameSheet(_ c: PersonClusterValue) -> some View {
        NavigationStack {
            Form {
                Section("人物名称") {
                    TextField("未命名人物", text: $renameText)
                }
            }
            .scrollContentBackground(.hidden)
            .background(PMColor.background)
            .navigationTitle("重命名")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { renameTarget = nil }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        Task { await rename(to: renameText) }
                        renameTarget = nil
                    }
                    .disabled(renameText.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func rename(to name: String) async {
        do { try await vm.rename(cluster, name: name) }
        catch { errorMessage = error.localizedDescription; showError = true }
    }
}

/// 组内成员缩略图
private struct MemberThumbnail: View {
    let localID: String
    let vm: PersonClusterViewModel
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                PMColor.surface2
            }
        }
        .onAppear {
            vm.loadImage(for: localID, size: CGSize(width: 220, height: 220)) { img in
                image = img
            }
        }
    }
}

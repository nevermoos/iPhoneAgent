import SwiftUI

struct PersonClusterView: View {
    @StateObject private var vm = PersonClusterViewModel(
        personRepo: AppContainer.shared.personRepo,
        photoLibrary: PhotoLibraryManager.shared
    )

    @State private var renameTarget: PersonClusterValue?
    @State private var mergeTarget: PersonClusterValue?
    @State private var renameText = ""
    @State private var showError = false
    @State private var errorMessage = ""

    private let columns = [
        GridItem(.flexible(), spacing: 14),
        GridItem(.flexible(), spacing: 14),
        GridItem(.flexible(), spacing: 14)
    ]

    var body: some View {
        Group {
            if vm.isLoading && vm.clusters.isEmpty {
                    ProgressView("正在识别人物…").tint(PMColor.textSecondary)
                } else if vm.clusters.isEmpty {
                    EmptyStateView(
                        icon: "person.2.fill",
                        title: "暂无人物",
                        message: "完成一次相册分析后，系统会自动把相似人脸归类为人物。"
                    )
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 16) {
                            PMPageHeader("人物",
                                         subtitle: "\(vm.clusters.count) 位人物 · 长按可重命名 / 合并")

                            LazyVGrid(columns: columns, spacing: 16) {
                                ForEach(vm.clusters) { cluster in
                                    personCell(cluster)
                                }
                            }
                            .padding(.horizontal, 20)
                        }
                        .padding(.vertical, 8)
                    }
                }
            }
            .background(PMColor.background)
            .navigationBarHidden(true)
            .navigationDestination(for: PersonClusterValue.self) { cluster in
                PersonClusterDetailView(cluster: cluster)
            }
        .task { await vm.reload() }
        .alert("出错了", isPresented: $showError) {
            Button("好", role: .cancel) {}
        } message: { Text(errorMessage) }
        .sheet(item: $renameTarget) { cluster in
            renameSheet(cluster)
        }
        .sheet(item: $mergeTarget) { cluster in
            MergeSheet(
                source: cluster,
                candidates: vm.clusters.filter { $0.clusterID != cluster.clusterID },
                vm: vm
            ) { target in
                Task { await vm.merge(cluster, into: target) }
            }
        }
    }

    private func personCell(_ cluster: PersonClusterValue) -> some View {
        NavigationLink(value: cluster) {
            VStack(alignment: .leading, spacing: 6) {
                PersonFaceCropImage(cluster: cluster, vm: vm)
                    .frame(height: 110)
                    .frame(maxWidth: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(alignment: .topTrailing) {
                        if cluster.isPinned {
                            Image(systemName: "star.fill")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(PMColor.accent)
                                .padding(6)
                                .background(Circle().fill(PMColor.background.opacity(0.85)))
                                .padding(6)
                        }
                    }

                Text(cluster.displayName ?? "未命名人物")
                    .font(.pm(15, weight: .semibold))
                    .foregroundStyle(PMColor.textPrimary)
                    .lineLimit(1)

                Text("\(cluster.memberCount) 张")
                    .font(.pm(13, weight: .regular))
                    .foregroundStyle(PMColor.textSecondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button {
                renameText = cluster.displayName ?? ""
                renameTarget = cluster
            } label: { Label("重命名", systemImage: "pencil") }
            Button {
                mergeTarget = cluster
            } label: { Label("合并", systemImage: "rectangle.merge") }
            Button {
                Task { await vm.togglePin(cluster) }
            } label: {
                Label(cluster.isPinned ? "取消置顶" : "置顶",
                      systemImage: cluster.isPinned ? "star.slash" : "star")
            }
        }
    }

    private func renameSheet(_ cluster: PersonClusterValue) -> some View {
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
                        Task { await rename(cluster, to: renameText) }
                        renameTarget = nil
                    }
                    .disabled(renameText.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func rename(_ cluster: PersonClusterValue, to name: String) async {
        do { try await vm.rename(cluster, name: name) }
        catch { errorMessage = error.localizedDescription; showError = true }
    }
}

/// 人脸缩略图（通过 PersonClusterViewModel 异步加载）
struct PersonFaceImage: View {
    let localID: String?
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
        .onAppear { load() }
    }

    private func load() {
        guard let localID, !localID.isEmpty else { return }
        vm.loadImage(for: localID, size: CGSize(width: 240, height: 240)) { img in
            image = img
        }
    }
}

/// 人脸裁切头像：按人物组代表照片中该人物的人脸框裁切，
/// 与人脉「相册聚类添加人物」的代表头像同一视觉（人脸特写，非整图）。
struct PersonFaceCropImage: View {
    let cluster: PersonClusterValue
    let vm: PersonClusterViewModel
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                // 占位：中性灰底 + 人形剪影（深浅两种主题风格下均适用）。
                ZStack {
                    Color(.systemGray5)
                    Image(systemName: "person.crop.circle")
                        .font(.system(size: 30, weight: .regular))
                        .foregroundStyle(Color(.systemGray3))
                }
            }
        }
        .onAppear { load() }
    }

    private func load() {
        vm.loadFaceCrop(for: cluster, size: CGSize(width: 240, height: 240)) { img in
            image = img
        }
    }
}

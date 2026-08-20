import SwiftUI
import Photos

/// 照片网格页：以 3 列网格展示某个相册内的照片，支持点选与批量删除。
struct PhotoGridView: View {
    let title: String
    let fetchResult: PHFetchResult<PHAsset>
    var startInSelectMode: Bool = false

    @StateObject private var manager = PhotoLibraryManager.shared
    @State private var items: [PhotoItem] = []
    @State private var selectionMode = false
    @State private var selectedIDs: Set<String> = []
    @State private var confirmDelete = false

    init(title: String, fetchResult: PHFetchResult<PHAsset>, startInSelectMode: Bool = false) {
        self.title = title
        self.fetchResult = fetchResult
        self.startInSelectMode = startInSelectMode
        self._selectionMode = State(initialValue: startInSelectMode)
    }

    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 2), count: 3)
    }

    var body: some View {
        VStack(spacing: 0) {
            PMSubPageBar(
                title: title,
                rightTitle: selectionMode
                    ? (selectedIDs.isEmpty ? "完成" : "删除(\(selectedIDs.count))")
                    : "选择",
                onRight: handleRightTap
            )

            if items.isEmpty {
                Spacer()
                EmptyStateView(
                    icon: "photo.on.rectangle.angled",
                    title: "暂无照片",
                    message: "该相簿当前没有可显示的照片。"
                )
                Spacer()
            } else {
                ScrollView {
                    VStack(spacing: 8) {
                        HStack {
                            Text("\(items.count) 张照片")
                                .font(.pm(13, weight: .regular))
                                .foregroundStyle(PMColor.textSecondary)
                            Spacer()
                        }
                        .padding(.horizontal, 16)

                        LazyVGrid(columns: columns, spacing: 2) {
                            ForEach(items) { item in
                                thumbnailCell(item)
                            }
                        }
                        .padding(.horizontal, 2)
                    }
                }
            }
        }
        .background(PMColor.background)
        .navigationBarHidden(true)
        .navigationDestination(for: PhotoDestination.self) { dest in
            if let asset = PhotoLibraryManager.shared.fetchAsset(localIdentifier: dest.localIdentifier) {
                PhotoDetailView(asset: asset)
            }
        }
        .onAppear { reload() }
        .onChange(of: manager.albums) { _ in reload() }
        .alert("确认删除", isPresented: $confirmDelete) {
            Button("取消", role: .cancel) {}
            Button("删除", role: .destructive) {
                deleteSelected()
            }
        } message: {
            Text("将永久删除选中的 \(selectedIDs.count) 张照片，此操作不可撤销。")
        }
    }

    @ViewBuilder
    private func thumbnailCell(_ item: PhotoItem) -> some View {
        let isSelected = selectedIDs.contains(item.id)
        let content = PhotoThumbnail(asset: item.asset)
            .frame(width: 124, height: 124)
            .clipped()
            .overlay(alignment: .topTrailing) {
                if selectionMode && isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 22))
                        .foregroundStyle(PMColor.accent)
                        .background(Circle().fill(PMColor.background))
                        .padding(6)
                }
            }
            .overlay(selectionMode && isSelected ? PMColor.accent.opacity(0.25) : Color.clear)
            .contentShape(Rectangle())

        if selectionMode {
            content
                .onTapGesture {
                    if isSelected { selectedIDs.remove(item.id) }
                    else { selectedIDs.insert(item.id) }
                }
        } else {
            NavigationLink(value: PhotoDestination(localIdentifier: item.asset.localIdentifier)) {
                content
            }
            .buttonStyle(.plain)
        }
    }

    private func reload() {
        var arr: [PhotoItem] = []
        for i in 0..<fetchResult.count {
            let asset = fetchResult.object(at: i)
            arr.append(PhotoItem(id: asset.localIdentifier, asset: asset))
        }
        items = arr
    }

    private func handleRightTap() {
        if selectionMode {
            if selectedIDs.isEmpty {
                selectionMode = false
            } else {
                confirmDelete = true
            }
        } else {
            selectionMode = true
        }
    }

    private func deleteSelected() {
        let assets = items.filter { selectedIDs.contains($0.id) }.map { $0.asset }
        manager.delete(assets) { _, _ in
            selectedIDs.removeAll()
            selectionMode = false
            reload()
        }
    }
}

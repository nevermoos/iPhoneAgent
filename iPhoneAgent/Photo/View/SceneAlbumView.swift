import SwiftUI
import Photos

/// 场景相册：展示某一场景标签下的全部照片。
struct SceneAlbumView: View {
    let tag: SceneTagValue

    @StateObject private var vm = SceneTagViewModel(sceneRepo: AppContainer.shared.sceneRepo)
    @State private var photos: [String] = []

    private let columns = [
        GridItem(.flexible(), spacing: 2),
        GridItem(.flexible(), spacing: 2),
        GridItem(.flexible(), spacing: 2)
    ]

    var body: some View {
        VStack(spacing: 0) {
            PMSubPageBar(title: tag.label)

            if photos.isEmpty {
                Spacer()
                EmptyStateView(
                    icon: "photo.on.rectangle.angled",
                    title: "暂无照片",
                    message: "该场景下还没有归入的照片。"
                )
                Spacer()
            } else {
                ScrollView {
                    VStack(spacing: 8) {
                        HStack {
                            Text("\(photos.count) 张照片")
                                .font(.pm(13, weight: .regular))
                                .foregroundStyle(PMColor.textSecondary)
                            Spacer()
                        }
                        .padding(.horizontal, 16)

                        LazyVGrid(columns: columns, spacing: 2) {
                            ForEach(photos, id: \.self) { localID in
                                NavigationLink(value: PhotoDestination(localIdentifier: localID)) {
                                    SceneThumbnail(localID: localID)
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
        }
        .background(PMColor.background)
        .navigationBarHidden(true)
        .navigationDestination(for: PhotoDestination.self) { dest in
            if let asset = PhotoLibraryManager.shared.fetchAsset(localIdentifier: dest.localIdentifier) {
                PhotoDetailView(asset: asset)
            }
        }
        .task { photos = await vm.photos(forTag: tag.tagID) }
    }
}

/// 场景照片缩略图
private struct SceneThumbnail: View {
    let localID: String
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
        guard let asset = PhotoLibraryManager.shared.fetchAsset(localIdentifier: localID) else { return }
        PhotoLibraryManager.shared.requestThumbnail(for: asset, size: CGSize(width: 240, height: 240)) { img in
            image = img
        }
    }
}

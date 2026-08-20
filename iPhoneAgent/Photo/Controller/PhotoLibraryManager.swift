import Photos
import SwiftUI

/// Controller 层：封装所有 Photos 框架的访问逻辑。
/// 负责相册权限申请、相册/照片拉取、缩略图与全图加载、以及删除操作。
/// 以单例形式供各 View 共享，并通过 `@Published` 驱动 SwiftUI 刷新。
final class PhotoLibraryManager: ObservableObject {

    static let shared = PhotoLibraryManager()

    @Published private(set) var albums: [Album] = []
    @Published var authorizationStatus: PHAuthorizationStatus = .notDetermined

    private let imageManager = PHImageManager.default()

    // MARK: - 权限

    /// 请求相册读写权限（iOS 14+ 使用 readWrite 级别，支持删除）。
    func requestAccess(completion: @escaping (Bool) -> Void) {
        let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        authorizationStatus = status

        if status == .notDetermined {
            PHPhotoLibrary.requestAuthorization(for: .readWrite) { [weak self] newStatus in
                DispatchQueue.main.async {
                    self?.authorizationStatus = newStatus
                    if newStatus == .authorized || newStatus == .limited {
                        self?.loadAlbums()
                    }
                    completion(newStatus == .authorized || newStatus == .limited)
                }
            }
        } else {
            if status == .authorized || status == .limited {
                loadAlbums()
            }
            completion(status == .authorized || status == .limited)
        }
    }

    // MARK: - 相册加载

    func loadAlbums() {
        var result: [Album] = []

        // 系统智能相册：所有照片、个人收藏、最近添加、截图、自拍
        let smartSubtypes: [PHAssetCollectionSubtype] = [
            .smartAlbumUserLibrary,
            .smartAlbumFavorites,
            .smartAlbumRecentlyAdded,
            .smartAlbumScreenshots,
            .smartAlbumSelfPortraits
        ]
        for subtype in smartSubtypes {
            let fetch = PHAssetCollection.fetchAssetCollections(
                with: .smartAlbum, subtype: subtype, options: nil
            )
            if let collection = fetch.firstObject {
                let assets = assets(in: collection)
                let title = collection.localizedTitle ?? "相册"
                result.append(Album(
                    id: collection.localIdentifier,
                    title: title,
                    assetCount: assets.count,
                    fetchResult: assets
                ))
            }
        }

        // 用户自建相簿
        let userCollections = PHCollectionList.fetchTopLevelUserCollections(with: nil)
        userCollections.enumerateObjects { collection, _, _ in
            guard let assetCollection = collection as? PHAssetCollection else { return }
            let assets = self.assets(in: assetCollection)
            let title = assetCollection.localizedTitle ?? "相簿"
            result.append(Album(
                id: assetCollection.localIdentifier,
                title: title,
                assetCount: assets.count,
                fetchResult: assets
            ))
        }

        DispatchQueue.main.async {
            self.albums = result
        }
    }

    private func assets(in collection: PHAssetCollection) -> PHFetchResult<PHAsset> {
        let options = PHFetchOptions()
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        return PHAsset.fetchAssets(in: collection, options: options)
    }

    // MARK: - 图片加载

    /// 异步请求缩略图，用于网格展示。
    func requestThumbnail(for asset: PHAsset, size: CGSize, completion: @escaping (UIImage?) -> Void) {
        let options = PHImageRequestOptions()
        options.deliveryMode = .opportunistic
        options.isSynchronous = false
        options.resizeMode = .fast
        imageManager.requestImage(for: asset, targetSize: size, contentMode: .aspectFill, options: options) { image, _ in
            completion(image)
        }
    }

    /// 异步请求全分辨率图片，用于详情页。
    func requestFullImage(for asset: PHAsset, completion: @escaping (UIImage?) -> Void) {
        let options = PHImageRequestOptions()
        options.deliveryMode = .highQualityFormat
        options.isSynchronous = false
        imageManager.requestImage(for: asset, targetSize: PHImageManagerMaximumSize, contentMode: .aspectFit, options: options) { image, _ in
            completion(image)
        }
    }

    // MARK: - 删除

    /// 删除指定照片资源。成功后重新加载相册列表。
    func delete(_ assets: [PHAsset], completion: @escaping (Bool, Error?) -> Void) {
        guard !assets.isEmpty else { completion(true, nil); return }

        PHPhotoLibrary.shared().performChanges({
            PHAssetChangeRequest.deleteAssets(assets as NSArray)
        }, completionHandler: { success, error in
            DispatchQueue.main.async {
                if success {
                    self.loadAlbums()
                }
                completion(success, error)
            }
        })
    }

    // MARK: - 分析辅助

    /// 拉取图库中全部图片资源的 localIdentifier（按创建时间升序，便于断点续算）。
    func fetchAllImageLocalIdentifiers() -> [String] {
        let options = PHFetchOptions()
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: true)]
        let fetch = PHAsset.fetchAssets(with: .image, options: options)
        var ids: [String] = []
        ids.reserveCapacity(fetch.count)
        for i in 0..<fetch.count {
            ids.append(fetch.object(at: i).localIdentifier)
        }
        return ids
    }

    /// 按 localIdentifier 取回单个 PHAsset。
    func fetchAsset(localIdentifier: String) -> PHAsset? {
        let result = PHAsset.fetchAssets(withLocalIdentifiers: [localIdentifier], options: nil)
        return result.firstObject
    }

    /// 异步加载用于人脸分析的中等分辨率图片。
    ///
    /// 关键修正：用 `.aspectFit` 而非 `.aspectFill`。`.aspectFill` 会按
    /// `targetSize` 等比缩放后**裁掉**超出尺寸的边缘——位于画面边缘的人脸会
    /// 被切掉一半，检测不到 → 漏聚类；而 `Vision`/`CoreML` 的人脸检测与对齐
    /// 都基于完整图像坐标系，缺半边脸会让关键点定位失败。
    /// `.aspectFit` 保证完整图像被保留（短边缩放、长边等比），不丢任何像素。
    ///
    /// 分辨率参考工程 `mbfAlignInputImageWidth = 384*4 = 1536`（最长边），
    /// 用 1536 既保证小脸可被检测，也控制峰值内存。
    func analysisImage(for localIdentifier: String) async -> UIImage? {
        guard let asset = fetchAsset(localIdentifier: localIdentifier) else { return nil }
        return await withCheckedContinuation { continuation in
            let options = PHImageRequestOptions()
            options.deliveryMode = .highQualityFormat
            options.isSynchronous = false
            options.resizeMode = .exact
            self.imageManager.requestImage(
                for: asset,
                targetSize: CGSize(width: 1536, height: 1536),
                contentMode: .aspectFit,
                options: options
            ) { image, _ in
                continuation.resume(returning: image)
            }
        }
    }
}

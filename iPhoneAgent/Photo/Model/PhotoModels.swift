import Foundation
import Photos

/// 表示一个相册（系统智能相册或用户自建相簿）。
/// 包装 `PHFetchResult<PHAsset>`，供 View 层直接读取照片集合。
struct Album: Identifiable, Hashable {
    let id: String
    let title: String
    let assetCount: Int
    let fetchResult: PHFetchResult<PHAsset>

    static func == (lhs: Album, rhs: Album) -> Bool {
        lhs.id == rhs.id
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}

/// 对单张照片 `PHAsset` 的轻量包装，便于在 SwiftUI 的 List / Grid 中使用。
struct PhotoItem: Identifiable {
    let id: String
    let asset: PHAsset

    var creationDate: Date? { asset.creationDate }
}

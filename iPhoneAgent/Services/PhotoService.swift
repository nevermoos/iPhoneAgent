// iPhoneAgent · Services Layer
// 照片检索与导出（PhotoKit）：按创建日期过滤、导出 JPEG 数据。

import Foundation
import Photos

struct PhotoAsset: Sendable {
    let localIdentifier: String
    let creationDate: Date
    let pixelWidth: Int
    let pixelHeight: Int
}

protocol PhotoServicing: Sendable {
    func requestAuthorization() async throws
    func fetchPhotos(on date: Date, limit: Int) async throws -> [PhotoAsset]
    func fetchPhotos(in interval: DateInterval, limit: Int) async throws -> [PhotoAsset]
    func countPhotos(in interval: DateInterval) async throws -> Int
    func exportData(_ asset: PhotoAsset) async throws -> Data
}

final class PhotoService: PhotoServicing {
    func requestAuthorization() async throws {
        let status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        guard status == .authorized || status == .limited else {
            throw AgentError.permissionDenied("照片库未授权（状态：\(status.rawValue)）")
        }
    }

    func fetchPhotos(on date: Date, limit: Int) async throws -> [PhotoAsset] {
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: date)
        guard let end = calendar.date(byAdding: .day, value: 1, to: start) else {
            throw AgentError.invalidArgument("无法计算当天结束时间")
        }
        return try await fetchPhotos(in: DateInterval(start: start, end: end), limit: limit)
    }

    func fetchPhotos(in interval: DateInterval, limit: Int = 60) async throws -> [PhotoAsset] {
        let options = PHFetchOptions()
        options.predicate = NSPredicate(
            format: "creationDate >= %@ AND creationDate <= %@",
            interval.start as NSDate, interval.end as NSDate
        )
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        options.fetchLimit = max(1, limit)

        let result = PHAsset.fetchAssets(with: options)
        var out: [PhotoAsset] = []
        result.enumerateObjects { asset, _, _ in
            out.append(PhotoAsset(
                localIdentifier: asset.localIdentifier,
                creationDate: asset.creationDate ?? Date(),
                pixelWidth: asset.pixelWidth,
                pixelHeight: asset.pixelHeight
            ))
        }
        return out
    }

    func countPhotos(in interval: DateInterval) async throws -> Int {
        let options = PHFetchOptions()
        options.predicate = NSPredicate(
            format: "creationDate >= %@ AND creationDate <= %@",
            interval.start as NSDate, interval.end as NSDate
        )
        return PHAsset.fetchAssets(with: options).count
    }

    func exportData(_ asset: PhotoAsset) async throws -> Data {
        guard let phAsset = PHAsset.fetchAssets(withLocalIdentifiers: [asset.localIdentifier], options: nil).firstObject else {
            throw AgentError.photoLibraryUnavailable
        }
        return try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Data, Error>) in
            let options = PHImageRequestOptions()
            options.deliveryMode = .highQualityFormat
            options.resizeMode = .fast
            PHImageManager.default().requestImageDataAndOrientation(for: phAsset, options: options) { data, _, _, _ in
                if let data, !data.isEmpty {
                    cont.resume(returning: data)
                } else {
                    cont.resume(throwing: AgentError.photoLibraryUnavailable)
                }
            }
        }
    }
}

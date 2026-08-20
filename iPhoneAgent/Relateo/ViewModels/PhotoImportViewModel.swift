import SwiftUI
import SwiftData
import Photos

/// 相册人脸聚类导入视图模型。
@MainActor
final class PhotoImportViewModel: ObservableObject {
    /// 导入阶段状态。
    enum ImportStatus: Equatable {
        case idle
        case requestingPermission
        case clustering
        case done
        case failed
    }

    @Published var status: ImportStatus = .idle
    @Published var clusters: [FaceCluster] = []
    @Published var isPermissionDenied = false
    @Published var errorMessage: String?

    /// 申请权限并聚类。
    func startClustering(permissionService: PermissionService, faceClusterService: FaceClusterService) async {
        status = .requestingPermission
        let permission = await permissionService.request(.photos)
        switch permission {
        case .authorized, .limited:
            break
        case .denied, .restricted:
            isPermissionDenied = true
            errorMessage = RelateoError.permissionDenied(kind: .photos).errorDescription
            status = .failed
            return
        case .notDetermined:
            break
        }

        status = .clustering
        do {
            let inputs = try await Self.loadPhotoInputs(limit: 200)
            guard !inputs.isEmpty else {
                errorMessage = RelateoError.faceDetectionFailed.errorDescription
                status = .failed
                return
            }
            // 进度通过 LoadingOverlay 的 indeterminate 形态展示，
            // 不在此处回写 progress，避免捕获非 Sendable 的 self 进入 @Sendable 闭包。
            let result = try await faceClusterService.clusterFaces(inputs)
            clusters = result
            status = .done
        } catch {
            errorMessage = (error as? RelateoError)?.errorDescription
                ?? RelateoError.unknown(error).errorDescription
            status = .failed
        }
    }

    // MARK: - 私有：加载相册图片

    /// 取最近 `limit` 张图片并转为 `RelateoFaceClusterInput`。
    private static func loadPhotoInputs(limit: Int) async throws -> [RelateoFaceClusterInput] {
        let options = PHFetchOptions()
        options.fetchLimit = limit
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        let assets = PHAsset.fetchAssets(with: .image, options: options)

        var inputs: [RelateoFaceClusterInput] = []
        for index in 0..<assets.count {
            let asset = assets.object(at: index)
            if let cg = await requestCGImage(for: asset) {
                inputs.append(RelateoFaceClusterInput(identifier: asset.localIdentifier, image: cg))
            }
        }
        return inputs
    }

    /// 请求单张图片的 CGImage（最长边缩至 1024 以提速）。
    private static func requestCGImage(for asset: PHAsset) async -> CGImage? {
        await withCheckedContinuation { continuation in
            var resumed = false
            let targetSize = CGSize(width: 1024, height: 1024)
            let options = PHImageRequestOptions()
            options.deliveryMode = .highQualityFormat
            options.resizeMode = .exact
            options.isSynchronous = false
            PHImageManager.default().requestImage(for: asset,
                                                  targetSize: targetSize,
                                                  contentMode: .aspectFit,
                                                  options: options) { uiImage, _ in
                guard !resumed else { return }
                resumed = true
                if let ui = uiImage, let cg = ImageUtils.cgImage(from: ui) {
                    continuation.resume(returning: cg)
                } else {
                    continuation.resume(returning: nil)
                }
            }
        }
    }
}

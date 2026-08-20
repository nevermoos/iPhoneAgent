import Foundation
import Photos
import Contacts

/// 权限种类。
enum RelateoPermissionKind {
    case photos
    case contacts
}

/// 权限状态（映射自系统公开 API 的授权结果）。
enum PermissionStatus {
    case notDetermined
    case authorized
    case limited
    case denied
    case restricted
}

/// 权限服务协议。
///
/// 所有方法为 `async`，便于在 SwiftUI 的 `Task` 中调用并统一错误兜底。
@MainActor
protocol PermissionService {
    /// 查询某类权限当前状态（不弹窗）。
    func status(_ kind: RelateoPermissionKind) async -> PermissionStatus
    /// 申请某类权限（首次会弹系统授权框）。
    func request(_ kind: RelateoPermissionKind) async -> PermissionStatus
}

/// 基于 Photos / Contacts 系统公开框架的本地实现。
@MainActor
final class LocalPermissionService: PermissionService {

    func status(_ kind: RelateoPermissionKind) async -> PermissionStatus {
        switch kind {
        case .photos:
            return Self.mapPhotoStatus(PHPhotoLibrary.authorizationStatus(for: .readWrite))
        case .contacts:
            return Self.mapContactStatus(CNContactStore.authorizationStatus(for: .contacts))
        }
    }

    func request(_ kind: RelateoPermissionKind) async -> PermissionStatus {
        switch kind {
        case .photos:
            let status = await withCheckedContinuation { continuation in
                PHPhotoLibrary.requestAuthorization(for: .readWrite) { status in
                    continuation.resume(returning: status)
                }
            }
            return Self.mapPhotoStatus(status)
        case .contacts:
            let granted = await withCheckedContinuation { continuation in
                CNContactStore().requestAccess(for: .contacts) { granted, _ in
                    continuation.resume(returning: granted)
                }
            }
            return granted ? .authorized : .denied
        }
    }

    // MARK: - 状态映射

    private static func mapPhotoStatus(_ status: PHAuthorizationStatus) -> PermissionStatus {
        switch status {
        case .notDetermined: return .notDetermined
        case .authorized: return .authorized
        case .limited: return .limited
        case .denied: return .denied
        case .restricted: return .restricted
        @unknown default: return .denied
        }
    }

    private static func mapContactStatus(_ status: CNAuthorizationStatus) -> PermissionStatus {
        switch status {
        case .notDetermined: return .notDetermined
        case .authorized: return .authorized
        case .limited: return .limited
        case .denied: return .denied
        case .restricted: return .restricted
        @unknown default: return .denied
        }
    }
}

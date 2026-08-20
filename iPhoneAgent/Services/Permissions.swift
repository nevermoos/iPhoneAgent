// iPhoneAgent · Services Layer
// 统一权限申请与状态查询（HealthKit / PhotoKit / CoreLocation / Contacts）。

import HealthKit
import Photos
import CoreLocation
import Contacts

enum PermissionKind: CaseIterable {
    case health
    case photoLibrary
    case location
    case contacts
}

enum AuthorizationStatus: Sendable {
    case notDetermined
    case restricted
    case denied
    case authorized
    case limited
}

enum Permissions {
    /// 触发一次授权请求。
    static func request(_ kind: PermissionKind) async throws {
        switch kind {
        case .health:
            try await HealthService().requestAuthorization()
        case .photoLibrary:
            try await PhotoService().requestAuthorization()
        case .location:
            try await LocationService().requestAuthorization()
        case .contacts:
            _ = try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Bool, Error>) in
                CNContactStore().requestAccess(for: .contacts) { granted, error in
                    if let error {
                        cont.resume(throwing: AgentError.permissionDenied(error.localizedDescription))
                    } else {
                        cont.resume(returning: granted)
                    }
                }
            }
        }
    }

    /// 读取当前授权状态（不弹窗）。
    static func status(_ kind: PermissionKind) async -> AuthorizationStatus {
        switch kind {
        case .health:
            guard HKHealthStore.isHealthDataAvailable() else { return .notDetermined }
            let status = HKHealthStore().authorizationStatus(
                for: HKObjectType.quantityType(forIdentifier: .stepCount)!
            )
            switch status {
            case .notDetermined: return .notDetermined
            case .sharingDenied: return .denied
            case .sharingAuthorized: return .authorized
            @unknown default: return .notDetermined
            }
        case .photoLibrary:
            let s = PHPhotoLibrary.authorizationStatus(for: .readWrite)
            switch s {
            case .notDetermined: return .notDetermined
            case .restricted: return .restricted
            case .denied: return .denied
            case .authorized: return .authorized
            case .limited: return .limited
            @unknown default: return .notDetermined
            }
        case .location:
            let s = CLLocationManager().authorizationStatus
            switch s {
            case .notDetermined: return .notDetermined
            case .restricted: return .restricted
            case .denied: return .denied
            case .authorizedAlways, .authorizedWhenInUse: return .authorized
            @unknown default: return .notDetermined
            }
        case .contacts:
            let s = CNContactStore.authorizationStatus(for: .contacts)
            switch s {
            case .notDetermined: return .notDetermined
            case .restricted: return .restricted
            case .denied: return .denied
            case .authorized: return .authorized
            case .limited: return .limited
            @unknown default: return .notDetermined
            }
        }
    }
}

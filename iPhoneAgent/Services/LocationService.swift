// iPhoneAgent · Services Layer
// 地理位置数据读取（CoreLocation）：当前位置 + 逆地理编码为可读地名。

import Foundation
import CoreLocation

@MainActor
final class LocationService: NSObject, CLLocationManagerDelegate, LocationServicing {
    private let manager = CLLocationManager()
    private var authContinuation: CheckedContinuation<Void, Error>?
    private var locContinuation: CheckedContinuation<CLLocation, Error>?

    func requestAuthorization() async throws {
        switch manager.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways:
            return
        case .denied, .restricted:
            throw AgentError.permissionDenied("定位权限被拒绝，请在系统设置中开启“位置”")
        case .notDetermined:
            try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
                authContinuation = cont
                manager.delegate = self
                manager.requestWhenInUseAuthorization()
            }
        @unknown default:
            return
        }
    }

    /// 获取当前位置并逆地理编码为可读地名。
    func fetchCurrentPlace() async throws -> LocationSnapshot {
        try await ensureAuthorized()
        let loc = try await withCheckedThrowingContinuation { (cont: CheckedContinuation<CLLocation, Error>) in
            locContinuation = cont
            manager.delegate = self
            manager.requestLocation()
        }
        let place = try await reverseGeocode(loc)
        return LocationSnapshot(
            place: place,
            latitude: loc.coordinate.latitude,
            longitude: loc.coordinate.longitude,
            authStatus: LocationService.statusString(manager.authorizationStatus)
        )
    }

    private func ensureAuthorized() async throws {
        switch manager.authorizationStatus {
        case .notDetermined:
            try await requestAuthorization()
        case .denied, .restricted:
            throw AgentError.permissionDenied("定位权限未授予，无法读取地理位置")
        default:
            return
        }
    }

    private func reverseGeocode(_ loc: CLLocation) async throws -> String {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<String, Error>) in
            CLGeocoder().reverseGeocodeLocation(loc) { places, err in
                if let err { cont.resume(throwing: err); return }
                if let p = places?.first {
                    let parts = [p.name, p.locality, p.administrativeArea, p.country].compactMap { $0 }
                    cont.resume(returning: parts.joined(separator: " · "))
                } else {
                    cont.resume(returning: "未知位置")
                }
            }
        }
    }

    nonisolated static func statusString(_ s: CLAuthorizationStatus) -> String {
        switch s {
        case .notDetermined: return "未决定"
        case .restricted: return "受限"
        case .denied: return "已拒绝"
        case .authorizedAlways: return "始终允许"
        case .authorizedWhenInUse: return "使用中允许"
        @unknown default: return "未知"
        }
    }

    // MARK: - CLLocationManagerDelegate

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let s = manager.authorizationStatus
        guard s != .notDetermined else { return }
        if let cont = authContinuation {
            authContinuation = nil
            if s == .authorizedWhenInUse || s == .authorizedAlways {
                cont.resume()
            } else {
                cont.resume(throwing: AgentError.permissionDenied("定位权限未授予"))
            }
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        if let loc = locations.first, let cont = locContinuation {
            locContinuation = nil
            cont.resume(returning: loc)
        }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        if let cont = locContinuation {
            locContinuation = nil
            cont.resume(throwing: AgentError.toolExecutionFailed("定位失败：\(error.localizedDescription)"))
        }
    }
}

struct LocationSnapshot: Sendable {
    let place: String
    let latitude: Double
    let longitude: Double
    let authStatus: String
}

protocol LocationServicing {
    func requestAuthorization() async throws
    func fetchCurrentPlace() async throws -> LocationSnapshot
}

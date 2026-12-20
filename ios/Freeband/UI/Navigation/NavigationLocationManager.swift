import CoreLocation
import Foundation

/// High-level GPS state used by the user location indicator and banners.
enum UserLocationState: Equatable {
    case acquiring
    case active
    case lowAccuracy
    case stale
    case permissionDenied
    case unavailable
}

/// Manages real CoreLocation GPS + Compass heading updates for the Navigation map tab.
/// Uses no hardcoded coordinates, no mock locations, and validates accuracy/freshness before publishing.
@MainActor
final class NavigationLocationManager: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published private(set) var authorizationStatus: CLAuthorizationStatus
    @Published private(set) var accuracyAuthorization: CLAccuracyAuthorization
    @Published private(set) var lastLocation: CLLocation?
    @Published private(set) var smoothedHeading: Double?
    @Published private(set) var headingAccuracy: CLLocationDirection = -1
    @Published private(set) var locationState: UserLocationState = .acquiring

    private let manager = CLLocationManager()
    private var isActive = false
    private var stalenessTimer: Timer?

    /// Thresholds for classifying accuracy & freshness.
    static let lowAccuracyThreshold: CLLocationAccuracy = 50
    static let staleAgeSeconds: TimeInterval = 30
    static let headingSmoothingFactor: Double = 0.25

    var isDenied: Bool {
        authorizationStatus == .denied || authorizationStatus == .restricted
    }

    var isReducedAccuracy: Bool {
        accuracyAuthorization == .reducedAccuracy
    }

    var hasValidHeading: Bool {
        guard let _ = smoothedHeading, headingAccuracy >= 0 else { return false }
        return locationState == .active || locationState == .lowAccuracy
    }

    override init() {
        authorizationStatus = manager.authorizationStatus
        accuracyAuthorization = manager.accuracyAuthorization
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.distanceFilter = kCLDistanceFilterNone
        manager.headingFilter = 1
        manager.headingOrientation = .portrait
        updateStateFromAuthorization()
    }

    func start() {
        isActive = true
        authorizationStatus = manager.authorizationStatus
        accuracyAuthorization = manager.accuracyAuthorization
        updateStateFromAuthorization()

        switch authorizationStatus {
        case .notDetermined:
            manager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse, .authorizedAlways:
            manager.startUpdatingLocation()
            if CLLocationManager.headingAvailable() {
                manager.startUpdatingHeading()
            }
            startStalenessTimer()
        default:
            break
        }
    }

    func stop() {
        isActive = false
        manager.stopUpdatingLocation()
        manager.stopUpdatingHeading()
        stalenessTimer?.invalidate()
        stalenessTimer = nil
    }

    // MARK: - CLLocationManagerDelegate

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        let accuracy = manager.accuracyAuthorization
        Task { @MainActor in
            self.authorizationStatus = status
            self.accuracyAuthorization = accuracy
            self.updateStateFromAuthorization()
            guard self.isActive else { return }
            if status == .authorizedWhenInUse || status == .authorizedAlways {
                self.manager.startUpdatingLocation()
                if CLLocationManager.headingAvailable() {
                    self.manager.startUpdatingHeading()
                }
                self.startStalenessTimer()
            } else {
                self.manager.stopUpdatingLocation()
                self.manager.stopUpdatingHeading()
                self.stalenessTimer?.invalidate()
                self.stalenessTimer = nil
            }
            #if DEBUG
            print("[GPS] auth=\(status.rawValue) precise=\(accuracy == .fullAccuracy)")
            #endif
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let latest = locations.last else { return }
        Task { @MainActor in
            guard latest.horizontalAccuracy >= 0 else { return }
            self.lastLocation = latest
            self.recomputeLocationState()
            #if DEBUG
            let age = Date().timeIntervalSince(latest.timestamp)
            print(String(
                format: "[GPS] lat=%.6f lon=%.6f acc=%.1fm course=%.1f speed=%.1fm/s age=%.1fs state=%@",
                latest.coordinate.latitude,
                latest.coordinate.longitude,
                latest.horizontalAccuracy,
                latest.course,
                latest.speed,
                age,
                String(describing: self.locationState)
            ))
            #endif
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateHeading newHeading: CLHeading) {
        Task { @MainActor in
            guard newHeading.headingAccuracy >= 0 else {
                self.headingAccuracy = -1
                self.smoothedHeading = nil
                return
            }
            // Prefer trueHeading when available; fall back to magneticHeading.
            let rawHeading = newHeading.trueHeading >= 0 ? newHeading.trueHeading : newHeading.magneticHeading
            guard rawHeading >= 0 else { return }

            self.headingAccuracy = newHeading.headingAccuracy
            if let current = self.smoothedHeading {
                self.smoothedHeading = Self.smoothAngle(from: current, to: rawHeading, factor: Self.headingSmoothingFactor)
            } else {
                self.smoothedHeading = rawHeading
            }

            #if DEBUG
            print(String(
                format: "[HEADING] true=%.1f mag=%.1f smoothed=%.1f acc=%.1f°",
                newHeading.trueHeading,
                newHeading.magneticHeading,
                self.smoothedHeading ?? -1,
                newHeading.headingAccuracy
            ))
            #endif
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in
            #if DEBUG
            print("[GPS] error=\(error.localizedDescription)")
            #endif
            if let clError = error as? CLError, clError.code == .denied {
                self.locationState = .permissionDenied
            } else if self.lastLocation == nil {
                self.locationState = .unavailable
            }
        }
    }

    // MARK: - Helpers

    private func updateStateFromAuthorization() {
        switch authorizationStatus {
        case .denied, .restricted:
            locationState = .permissionDenied
        case .notDetermined:
            locationState = .acquiring
        case .authorizedWhenInUse, .authorizedAlways:
            recomputeLocationState()
        @unknown default:
            locationState = .unavailable
        }
    }

    private func recomputeLocationState() {
        guard !isDenied else {
            locationState = .permissionDenied
            return
        }
        guard let location = lastLocation else {
            locationState = .acquiring
            return
        }
        let age = Date().timeIntervalSince(location.timestamp)
        if age > Self.staleAgeSeconds {
            locationState = .stale
        } else if location.horizontalAccuracy > Self.lowAccuracyThreshold || isReducedAccuracy {
            locationState = .lowAccuracy
        } else {
            locationState = .active
        }
    }

    private func startStalenessTimer() {
        stalenessTimer?.invalidate()
        stalenessTimer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.recomputeLocationState()
            }
        }
    }

    /// Shortest-path circular interpolation in degrees [0, 360) to avoid jitter across North.
    private static func smoothAngle(from current: Double, to target: Double, factor: Double) -> Double {
        var delta = (target - current).truncatingRemainder(dividingBy: 360)
        if delta > 180 { delta -= 360 }
        if delta < -180 { delta += 360 }
        var result = (current + delta * factor).truncatingRemainder(dividingBy: 360)
        if result < 0 { result += 360 }
        return result
    }
}

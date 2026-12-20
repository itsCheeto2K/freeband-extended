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

/// Active source driving the Blue Dot heading cone.
enum HeadingSource: String {
    case deviceHeading
    case gpsCourse
    case none
}

/// Computes the signed shortest angular distance in degrees `(-180, 180]` from `current` to `target`.
func shortestAngleDelta(from current: Double, to target: Double) -> Double {
    var delta = (target - current).truncatingRemainder(dividingBy: 360)
    if delta > 180 { delta -= 360 }
    if delta < -180 { delta += 360 }
    return delta
}

/// Dedicated ObservableObject for heading updates so compass ticks ONLY re-render
/// the heading cone leaf view — never `NavigationMapView`, `Map`, or `PlaceDetailSheet`.
@MainActor
final class NavigationHeadingManager: ObservableObject {
    /// Continuous **unwrapped** heading in degrees (may exceed [0, 360) so interpolation never spins 360°).
    @Published private(set) var unwrappedHeading: Double?
    @Published private(set) var headingAccuracy: CLLocationDirection = -1
    @Published private(set) var source: HeadingSource = .none

    // Tuning parameters (initial values for real-device tuning)
    static let deadbandDegrees: Double = 2.5
    static let smoothingTimeConstant: TimeInterval = 0.22 // seconds
    static let maxAcceptableAccuracy: CLLocationDirection = 35
    static let minPublishInterval: TimeInterval = 1.0 / 20.0 // ~20 Hz UI ceiling

    private var smoothedHeading: Double?
    private var lastAcceptedRawHeading: Double?
    private var lastUpdateTimestamp: TimeInterval?
    private var lastPublishTimestamp: TimeInterval = 0
    private var lastDebugLogTimestamp: TimeInterval = 0

    func updateDeviceHeading(_ newHeading: CLHeading) {
        guard newHeading.headingAccuracy >= 0,
              newHeading.headingAccuracy <= Self.maxAcceptableAccuracy else {
            #if DEBUG
            logThrottled("rejected acc=\(String(format: "%.1f", newHeading.headingAccuracy))°")
            #endif
            return
        }

        // Prefer trueHeading when valid; fallback to magneticHeading only if no trueHeading is available
        let rawHeading = newHeading.trueHeading >= 0 ? newHeading.trueHeading : newHeading.magneticHeading
        guard rawHeading >= 0 else { return }

        ingest(rawHeading: rawHeading, accuracy: newHeading.headingAccuracy, source: .deviceHeading, rawTrue: newHeading.trueHeading, rawMag: newHeading.magneticHeading)
    }

    func updateGPSCourse(_ location: CLLocation, isActiveNavigation: Bool) {
        guard isActiveNavigation,
              location.speed >= 1.8, // ~6.5 km/h hysteresis before preferring GPS course
              location.course >= 0,
              location.courseAccuracy >= 0,
              location.courseAccuracy <= Self.maxAcceptableAccuracy else {
            return
        }
        ingest(rawHeading: location.course, accuracy: location.courseAccuracy, source: .gpsCourse, rawTrue: -1, rawMag: -1)
    }

    func clear() {
        smoothedHeading = nil
        lastAcceptedRawHeading = nil
        lastUpdateTimestamp = nil
        unwrappedHeading = nil
        headingAccuracy = -1
        source = .none
    }

    private func ingest(
        rawHeading: Double,
        accuracy: CLLocationDirection,
        source newSource: HeadingSource,
        rawTrue: Double,
        rawMag: Double
    ) {
        let now = ProcessInfo.processInfo.systemUptime

        // First valid sample initializes the continuous smoothed angle immediately
        guard let currentSmoothed = smoothedHeading,
              let lastAccepted = lastAcceptedRawHeading,
              let lastTime = lastUpdateTimestamp else {
            smoothedHeading = rawHeading
            lastAcceptedRawHeading = rawHeading
            lastUpdateTimestamp = now
            lastPublishTimestamp = now
            headingAccuracy = accuracy
            source = newSource
            unwrappedHeading = rawHeading
            return
        }

        // Deadband compared against last ACCEPTED raw heading so slow turns still accumulate cleanly
        let rawDelta = shortestAngleDelta(from: lastAccepted, to: rawHeading)
        if abs(rawDelta) < Self.deadbandDegrees {
            return
        }

        let dt = min(max(now - lastTime, 0.005), 0.5)
        let delta = shortestAngleDelta(from: currentSmoothed, to: rawHeading)
        let alpha = 1.0 - exp(-dt / Self.smoothingTimeConstant)

        // Keep continuous UNWRAPPED heading — NEVER modulo back to [0, 360)!
        let nextSmoothed = currentSmoothed + alpha * delta

        smoothedHeading = nextSmoothed
        lastAcceptedRawHeading = rawHeading
        lastUpdateTimestamp = now
        headingAccuracy = accuracy
        source = newSource

        // Throttle SwiftUI publish rate (~20 Hz)
        if now - lastPublishTimestamp >= Self.minPublishInterval {
            lastPublishTimestamp = now
            unwrappedHeading = nextSmoothed
        }

        #if DEBUG
        if now - lastDebugLogTimestamp >= 0.4 {
            lastDebugLogTimestamp = now
            print(String(
                format: "[HEADING] src=%@ raw=%.1f (t=%.1f m=%.1f) prev=%.1f Δ=%.1f smooth=%.1f acc=%.1f° dt=%.3fs",
                newSource.rawValue, rawHeading, rawTrue, rawMag, currentSmoothed, delta, nextSmoothed, accuracy, dt
            ))
        }
        #endif
    }

    #if DEBUG
    private func logThrottled(_ message: String) {
        let now = ProcessInfo.processInfo.systemUptime
        if now - lastDebugLogTimestamp >= 1.5 {
            lastDebugLogTimestamp = now
            print("[HEADING] \(message)")
        }
    }
    #endif
}

/// Manages real CoreLocation GPS updates for the Navigation map tab.
/// Heading ticks are forwarded to `headingManager` so this object does NOT trigger
/// full `NavigationMapView` / `PlaceDetailSheet` re-renders on every compass movement.
@MainActor
final class NavigationLocationManager: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published private(set) var authorizationStatus: CLAuthorizationStatus
    @Published private(set) var accuracyAuthorization: CLAccuracyAuthorization
    @Published private(set) var lastLocation: CLLocation?
    @Published private(set) var locationState: UserLocationState = .acquiring

    /// Separate observable object observed ONLY by the heading cone leaf view.
    let headingManager = NavigationHeadingManager()

    var isActiveNavigation = false

    private let manager = CLLocationManager()
    private var isActive = false
    private var stalenessTimer: Timer?

    static let lowAccuracyThreshold: CLLocationAccuracy = 50
    static let staleAgeSeconds: TimeInterval = 30

    var isDenied: Bool {
        authorizationStatus == .denied || authorizationStatus == .restricted
    }

    var isReducedAccuracy: Bool {
        accuracyAuthorization == .reducedAccuracy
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
                self.headingManager.clear()
                self.stalenessTimer?.invalidate()
                self.stalenessTimer = nil
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let latest = locations.last else { return }
        Task { @MainActor in
            guard latest.horizontalAccuracy >= 0 else { return }
            self.lastLocation = latest
            self.recomputeLocationState()
            if self.isActiveNavigation {
                self.headingManager.updateGPSCourse(latest, isActiveNavigation: true)
            }
            #if DEBUG
            let age = Date().timeIntervalSince(latest.timestamp)
            print(String(
                format: "[GPS] lat=%.6f lon=%.6f acc=%.1fm speed=%.1fm/s age=%.1fs state=%@",
                latest.coordinate.latitude,
                latest.coordinate.longitude,
                latest.horizontalAccuracy,
                latest.speed,
                age,
                String(describing: self.locationState)
            ))
            #endif
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateHeading newHeading: CLHeading) {
        Task { @MainActor in
            // While navigating with strong GPS course, headingManager already uses course; otherwise use device heading
            if self.isActiveNavigation, let loc = self.lastLocation, loc.speed >= 1.8, loc.courseAccuracy >= 0, loc.courseAccuracy <= 30 {
                return
            }
            self.headingManager.updateDeviceHeading(newHeading)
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
}

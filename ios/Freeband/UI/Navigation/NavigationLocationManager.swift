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

/// Pure sensor-to-target heading controller with **zero `@Published` SwiftUI churn**.
/// Separates:
/// - `rawHeading`: last raw sensor reading
/// - `filteredHeading`: deadband-filtered reading
/// - `targetHeading`: continuous unwrapped target angle sent directly to the UIKit `CADisplayLink` layer
/// - `cameraHeading`: current map camera heading (updated without triggering `NavigationMapView.body` rebuilds)
@MainActor
final class NavigationHeadingManager {
    private(set) var rawHeading: Double?
    private(set) var filteredHeading: Double?
    private(set) var targetHeading: Double?
    private(set) var headingAccuracy: CLLocationDirection = -1
    private(set) var cameraHeading: Double = 0
    private(set) var source: HeadingSource = .none

    /// Direct UIKit callback so `HeadingConeUIView` wakes its `CADisplayLink` with zero SwiftUI invalidation.
    var onStateChanged: ((_ targetHeading: Double?, _ cameraHeading: Double, _ accuracy: CLLocationDirection) -> Void)?
    /// Optional lightweight callback for `MapCompassButton` real-time rotation without parent rebuilds.
    var onCameraHeadingChanged: ((_ cameraHeading: Double) -> Void)?

    // Responsive tuning parameters for 60Hz CADisplayLink interpolation
    static let deadbandDegrees: Double = 1.5
    static let maxAcceptableAccuracy: CLLocationDirection = 35
    static let gpsCourseEnterSpeed: CLLocationSpeed = 2.0 // m/s (~7.2 km/h)
    static let gpsCourseExitSpeed: CLLocationSpeed = 1.0  // m/s (~3.6 km/h)

    private var usingGPSCourse = false
    private var lastDebugLogTimestamp: TimeInterval = 0
    private var sensorUpdateCount: Int = 0
    private var sensorWindowStart: TimeInterval = ProcessInfo.processInfo.systemUptime

    func setCameraHeading(_ heading: Double) {
        guard abs(shortestAngleDelta(from: cameraHeading, to: heading)) > 0.1 else { return }
        cameraHeading = heading
        onStateChanged?(targetHeading, cameraHeading, headingAccuracy)
        onCameraHeadingChanged?(cameraHeading)
    }

    func updateDeviceHeading(_ newHeading: CLHeading) {
        guard newHeading.headingAccuracy >= 0,
              newHeading.headingAccuracy <= Self.maxAcceptableAccuracy else {
            #if DEBUG
            logThrottled("rejected acc=\(String(format: "%.1f", newHeading.headingAccuracy))°")
            #endif
            return
        }

        let heading = newHeading.trueHeading >= 0 ? newHeading.trueHeading : newHeading.magneticHeading
        guard heading >= 0 else { return }

        ingest(raw: heading, accuracy: newHeading.headingAccuracy, newSource: .deviceHeading)
    }

    func updateGPSCourse(_ location: CLLocation, isActiveNavigation: Bool) {
        guard isActiveNavigation else {
            usingGPSCourse = false
            return
        }
        let hasValidCourse = location.course >= 0 &&
            location.courseAccuracy >= 0 &&
            location.courseAccuracy <= Self.maxAcceptableAccuracy

        // Hysteresis prevents rapid flipping between GPS course and device heading
        if usingGPSCourse {
            if !hasValidCourse || location.speed < Self.gpsCourseExitSpeed {
                usingGPSCourse = false
                return
            }
        } else {
            guard hasValidCourse, location.speed >= Self.gpsCourseEnterSpeed else { return }
            usingGPSCourse = true
        }
        ingest(raw: location.course, accuracy: location.courseAccuracy, newSource: .gpsCourse)
    }

    var prefersGPSCourse: Bool { usingGPSCourse }

    func clear() {
        rawHeading = nil
        filteredHeading = nil
        targetHeading = nil
        headingAccuracy = -1
        source = .none
        onStateChanged?(nil, cameraHeading, -1)
    }

    private func ingest(raw: Double, accuracy: CLLocationDirection, newSource: HeadingSource) {
        rawHeading = raw
        headingAccuracy = accuracy
        source = newSource

        let now = ProcessInfo.processInfo.systemUptime
        sensorUpdateCount += 1

        guard let prevFiltered = filteredHeading, let prevTarget = targetHeading else {
            filteredHeading = raw
            targetHeading = raw
            onStateChanged?(raw, cameraHeading, accuracy)
            return
        }

        // Deadband compared against last accepted filtered heading so slow turns accumulate cleanly
        let rawDelta = shortestAngleDelta(from: prevFiltered, to: raw)
        if abs(rawDelta) < Self.deadbandDegrees {
            return
        }

        // Continuous unwrapped target heading — never modulo back to [0, 360)
        let delta = shortestAngleDelta(from: prevTarget, to: raw)
        let nextTarget = prevTarget + delta

        filteredHeading = raw
        targetHeading = nextTarget
        onStateChanged?(nextTarget, cameraHeading, accuracy)

        #if DEBUG
        if now - lastDebugLogTimestamp >= 0.5 {
            let elapsed = max(now - sensorWindowStart, 0.001)
            let hz = Double(sensorUpdateCount) / elapsed
            lastDebugLogTimestamp = now
            sensorUpdateCount = 0
            sensorWindowStart = now
            print(String(
                format: "[HEADING] src=%@ raw=%.1f target=%.1f Δ=%.1f cam=%.1f acc=%.1f° %.1fHz",
                newSource.rawValue, raw, nextTarget, delta, cameraHeading, accuracy, hz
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
/// Heading ticks go straight into `headingManager` (no SwiftUI body rebuilds).
@MainActor
final class NavigationLocationManager: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published private(set) var authorizationStatus: CLAuthorizationStatus
    @Published private(set) var accuracyAuthorization: CLAccuracyAuthorization
    @Published private(set) var rawLocation: CLLocation?
    @Published private(set) var lastLocation: CLLocation?
    @Published private(set) var locationState: UserLocationState = .acquiring

    /// Zero-SwiftUI-churn heading controller wired directly to `HeadingConeUIView`'s `CADisplayLink`.
    let headingManager = NavigationHeadingManager()

    var isActiveNavigation = false
    private var maxPlausibleSpeed: CLLocationSpeed = 65.0
    private var consecutiveJumpRejections = 0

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
        manager.activityType = .other
        manager.pausesLocationUpdatesAutomatically = true
        manager.headingFilter = 1
        manager.headingOrientation = .portrait
        updateStateFromAuthorization()
    }

    func setActiveNavigation(_ active: Bool, transportMode: PlaceTransportMode) {
        isActiveNavigation = active
        if active {
            manager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
            manager.distanceFilter = kCLDistanceFilterNone
            manager.activityType = transportMode == .walking ? .fitness : .automotiveNavigation
            maxPlausibleSpeed = transportMode == .walking ? 15.0 : 65.0
            manager.pausesLocationUpdatesAutomatically = false
            manager.allowsBackgroundLocationUpdates = true
        } else {
            manager.desiredAccuracy = kCLLocationAccuracyBest
            manager.distanceFilter = kCLDistanceFilterNone
            manager.activityType = .other
            maxPlausibleSpeed = 65.0
            manager.pausesLocationUpdatesAutomatically = true
            manager.allowsBackgroundLocationUpdates = false
            consecutiveJumpRejections = 0
        }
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
            self.rawLocation = latest

            let age = Date().timeIntervalSince(latest.timestamp)
            let maxAge: TimeInterval = self.isActiveNavigation ? 15 : 60
            guard age >= -5.0, age <= maxAge else { return }

            if self.isActiveNavigation &&
                !LocationJumpValidator.isPlausible(
                    candidate: latest,
                    previous: self.lastLocation,
                    maxSpeedMetersPerSecond: self.maxPlausibleSpeed
                ) &&
                self.consecutiveJumpRejections < 2 {
                self.consecutiveJumpRejections += 1
                #if DEBUG
                print("[GPS] rejected implausible jump acc=\(String(format: "%.1f", latest.horizontalAccuracy))m")
                #endif
                return
            }

            self.consecutiveJumpRejections = 0
            self.lastLocation = latest
            self.recomputeLocationState()
            if self.isActiveNavigation {
                self.headingManager.updateGPSCourse(latest, isActiveNavigation: true)
            }
            #if DEBUG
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
            if self.isActiveNavigation && self.headingManager.prefersGPSCourse {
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

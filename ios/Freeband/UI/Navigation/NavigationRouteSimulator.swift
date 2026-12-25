import CoreLocation
import Foundation
import MapKit

/// Pure deterministic route-interpolation engine used by `NavigationRouteSimulator`
/// and exercised directly by Swift CI tests.
struct RouteSimulatorEngine {
    let geometry: RouteGeometryIndex
    var distanceAlongRoute: CLLocationDistance = 0

    mutating func advance(
        speedMetersPerSecond: CLLocationSpeed,
        dt: TimeInterval,
        lateralOffsetMeters: CLLocationDistance = 0,
        timestamp: Date = Date()
    ) -> CLLocation? {
        guard !geometry.segments.isEmpty else { return nil }
        distanceAlongRoute = min(geometry.totalLengthMeters, distanceAlongRoute + max(0, speedMetersPerSecond * dt))

        // Locate active segment for current distanceAlongRoute
        var chosen = geometry.segments[geometry.segments.count - 1]
        for seg in geometry.segments {
            if distanceAlongRoute <= seg.cumulativeStartMeters + seg.lengthMeters {
                chosen = seg
                break
            }
        }
        let localDist = max(0, distanceAlongRoute - chosen.cumulativeStartMeters)
        let t = chosen.lengthMeters > 0 ? min(1.0, localDist / chosen.lengthMeters) : 0.0
        let baseLat = chosen.startCoordinate.latitude + t * (chosen.endCoordinate.latitude - chosen.startCoordinate.latitude)
        let baseLon = chosen.startCoordinate.longitude + t * (chosen.endCoordinate.longitude - chosen.startCoordinate.longitude)

        let coord: CLLocationCoordinate2D
        if abs(lateralOffsetMeters) > 0.1 {
            // Apply lateral offset perpendicular (+90 deg) to segment bearing
            let perpRad = (chosen.bearingDegrees + 90.0) * .pi / 180.0
            let dLat = (lateralOffsetMeters * cos(perpRad)) / 111_320.0
            let dLon = (lateralOffsetMeters * sin(perpRad)) / (111_320.0 * max(cos(baseLat * .pi / 180.0), 0.1))
            coord = CLLocationCoordinate2D(latitude: baseLat + dLat, longitude: baseLon + dLon)
        } else {
            coord = CLLocationCoordinate2D(latitude: baseLat, longitude: baseLon)
        }

        return CLLocation(
            coordinate: coord,
            altitude: 0,
            horizontalAccuracy: 8.0,
            verticalAccuracy: 8.0,
            course: chosen.bearingDegrees,
            courseAccuracy: 5.0,
            speed: speedMetersPerSecond,
            speedAccuracy: 1.0,
            timestamp: timestamp
        )
    }
}

/// Built-in GPS Route Simulator for at-home verification on iPhone + Redmi Watch 5 Active.
@MainActor
final class NavigationRouteSimulator: ObservableObject {
    @Published private(set) var isRunning = false
    @Published var speedMultiplier: Double = 1.0
    @Published private(set) var alleyNoiseTicksRemaining = 0
    @Published private(set) var offRouteTicksRemaining = 0
    @Published private(set) var lastSimulatedLocation: CLLocation?

    private var engine: RouteSimulatorEngine?
    private var timer: Timer?
    private var activeRouteID: ObjectIdentifier?
    private var onTick: ((CLLocation) -> Void)?

    private static let baseSpeedMetersPerSecond: CLLocationSpeed = 10.0 // 36 km/h

    func start(route: MKRoute, onTick: @escaping (CLLocation) -> Void) {
        stop()
        let geometry = RouteGeometryIndex(polyline: route.polyline)
        guard !geometry.segments.isEmpty else { return }
        self.engine = RouteSimulatorEngine(geometry: geometry, distanceAlongRoute: 0)
        self.activeRouteID = ObjectIdentifier(route)
        self.onTick = onTick
        self.isRunning = true

        emitTick()
        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.emitTick()
            }
        }
    }

    func syncRoute(_ newRoute: MKRoute) {
        guard isRunning else { return }
        let newID = ObjectIdentifier(newRoute)
        guard newID != activeRouteID else { return }
        activeRouteID = newID
        let geometry = RouteGeometryIndex(polyline: newRoute.polyline)
        guard !geometry.segments.isEmpty else { return }

        var initialProgress: CLLocationDistance = 0
        if let last = lastSimulatedLocation,
           let match = geometry.match(location: last, previousDistanceAlongRoute: nil, elapsedSeconds: nil) {
            initialProgress = match.distanceAlongRoute
        }
        engine = RouteSimulatorEngine(geometry: geometry, distanceAlongRoute: initialProgress)
        offRouteTicksRemaining = 0
    }

    func injectAlleyNoise() {
        guard isRunning else { return }
        alleyNoiseTicksRemaining = 4
    }

    func injectOffRouteDeviation() {
        guard isRunning else { return }
        offRouteTicksRemaining = 5
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        isRunning = false
        alleyNoiseTicksRemaining = 0
        offRouteTicksRemaining = 0
        engine = nil
        activeRouteID = nil
        onTick = nil
    }

    private func emitTick() {
        guard isRunning, var eng = engine else { return }
        var lateralOffset: CLLocationDistance = 0
        if offRouteTicksRemaining > 0 {
            lateralOffset = 80.0
            offRouteTicksRemaining -= 1
        } else if alleyNoiseTicksRemaining > 0 {
            lateralOffset = (alleyNoiseTicksRemaining % 2 == 0) ? 15.0 : -15.0
            alleyNoiseTicksRemaining -= 1
        }

        let speed = Self.baseSpeedMetersPerSecond * speedMultiplier
        guard let loc = eng.advance(speedMetersPerSecond: speed, dt: 1.0, lateralOffsetMeters: lateralOffset, timestamp: Date()) else {
            return
        }
        engine = eng
        lastSimulatedLocation = loc
        onTick?(loc)
    }
}

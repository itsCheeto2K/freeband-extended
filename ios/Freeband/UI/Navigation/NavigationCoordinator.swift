import CoreLocation
import MapKit
import SwiftUI

/// Single unified screen state machine for the Navigation tab.
enum NavigationMode: Equatable {
    case exploring
    case placeDetail
    case calculatingRoute
    case routePreview
    case activeNavigation
    case arrived
}

/// Placement result for a route ETA pill after collision checking.
struct ETALabelPlacement: Identifiable {
    let route: NormalizedRoute
    let coordinate: CLLocationCoordinate2D
    let isSelected: Bool
    var id: String { route.id }
}

struct SavedTrip: Codable, Identifiable, Equatable {
    var id: String
    var destinationName: String
    var destinationLatitude: Double
    var destinationLongitude: Double
    var transportMode: String
    var savedAt: Date
}

/// Unified coordinator managing Route Preview (Flow A), Direct Start (Flow B),
/// Active Navigation session, GPS progress tracking along geometry, auto-reroute
/// (preserving provider & motorcycle profile with zero fallback to automobile),
/// and deduplicated Redmi Watch 5 Active alerts.
@MainActor
final class NavigationCoordinator: ObservableObject {
    @Published var mode: NavigationMode = .exploring

    // Endpoints
    @Published var customOrigin: MapPlaceResult? // nil = current GPS ("Vị trí của bạn")
    @Published var destination: MapPlaceResult?

    // Route options & preferences (persisted via AppStorage)
    @AppStorage("freeband.nav.transportMode") private var storedTransportMode: String = PlaceTransportMode.automobile.rawValue
    @AppStorage("freeband.nav.avoidTolls") var avoidTolls: Bool = false {
        willSet { objectWillChange.send() }
    }
    @AppStorage("freeband.nav.avoidHighways") var avoidHighways: Bool = false {
        willSet { objectWillChange.send() }
    }

    @Published private(set) var routeOptions: [NormalizedRoute] = []
    @Published var selectedRouteID: String?
    @Published private(set) var isLoadingRoutes = false
    @Published var routeError: String?
    @Published private(set) var modeETAs: [PlaceTransportMode: String] = [:]

    // Active navigation progress
    @Published private(set) var activeRoute: NormalizedRoute?
    @Published private(set) var currentStepIndex: Int = 0
    @Published private(set) var distanceToNextTurn: CLLocationDistance = 0
    @Published private(set) var remainingDistance: CLLocationDistance = 0
    @Published private(set) var remainingTime: TimeInterval = 0
    @Published private(set) var isRerouting = false
    @Published private(set) var watchNotificationStatus: String?

    // Saved trips (separate from saved places)
    @Published private(set) var savedTrips: [SavedTrip] = []

    /// Speed-compensated, emoji-free watch alert engine for Redmi Watch 5 Active.
    let alertEngine = WatchNavigationAlertEngine()

    private let appleProvider = AppleRoutingProvider()
    private let valhallaProvider = ValhallaRoutingProvider()

    private var routeTask: Task<Void, Never>?
    private var rerouteTask: Task<Void, Never>?
    private var lastAlertKey: String?
    private var offRouteCount = 0

    private static let savedTripsKey = "freeband.nav.savedTrips"
    private static let offRouteThresholdMeters: CLLocationDistance = 55
    private static let stepAdvanceMeters: CLLocationDistance = 28
    private static let arrivalThresholdMeters: CLLocationDistance = 35

    var transportMode: PlaceTransportMode {
        get { PlaceTransportMode(rawValue: storedTransportMode) ?? .automobile }
        set {
            guard newValue.rawValue != storedTransportMode else { return }
            objectWillChange.send()
            storedTransportMode = newValue.rawValue
        }
    }

    var selectedRoute: NormalizedRoute? {
        if let id = selectedRouteID, let match = routeOptions.first(where: { $0.id == id }) {
            return match
        }
        return routeOptions.first
    }

    var alternativeRoutes: [NormalizedRoute] {
        guard let selectedID = selectedRoute?.id else { return [] }
        return routeOptions.filter { $0.id != selectedID }
    }

    var isSelectedRouteRecommended: Bool {
        selectedRoute?.id == routeOptions.first?.id
    }

    var currentManeuver: NormalizedManeuver? {
        guard let maneuvers = activeRoute?.maneuvers, maneuvers.indices.contains(currentStepIndex) else { return nil }
        return maneuvers[currentStepIndex]
    }

    var nextManeuver: NormalizedManeuver? {
        guard let maneuvers = activeRoute?.maneuvers else { return nil }
        let idx = currentStepIndex + 1
        guard maneuvers.indices.contains(idx) else { return nil }
        return maneuvers[idx]
    }

    var isCurrentTripSaved: Bool {
        guard let dest = destination else { return false }
        return savedTrips.contains {
            $0.destinationName == dest.name &&
            abs($0.destinationLatitude - dest.coordinate.latitude) < 0.0002 &&
            abs($0.destinationLongitude - dest.coordinate.longitude) < 0.0002
        }
    }

    init() {
        loadSavedTrips()
    }

    private func provider(for mode: PlaceTransportMode) -> RoutingProvider {
        mode == .motorcycle ? valhallaProvider : appleProvider
    }

    // MARK: - Flow A: Route Preview

    func enterRoutePreview(destination: MapPlaceResult, userLocation: CLLocation?) {
        self.destination = destination
        self.customOrigin = nil
        self.mode = .routePreview
        self.modeETAs = [:]
        calculateRoutes(userLocation: userLocation)
    }

    func enterRoutePreview(
        origin: MapPlaceResult?,
        destination: MapPlaceResult,
        preferredMode: PlaceTransportMode?,
        userLocation: CLLocation?
    ) {
        self.destination = destination
        self.customOrigin = origin
        if let preferredMode {
            self.transportMode = preferredMode
        }
        self.mode = .routePreview
        self.modeETAs = [:]
        calculateRoutes(userLocation: userLocation)
    }

    func swapEndpoints(userLocation: CLLocation?) {
        guard let currentDest = destination else { return }
        if let origin = customOrigin {
            customOrigin = currentDest
            destination = origin
            calculateRoutes(userLocation: userLocation)
        } else if let gps = userLocation {
            customOrigin = currentDest
            destination = MapPlaceResult(
                stored: StoredPlace(
                    id: "gps-origin-\(String(format: "%.4f", gps.coordinate.latitude))",
                    name: "Vị trí của bạn",
                    subtitle: "",
                    latitude: gps.coordinate.latitude,
                    longitude: gps.coordinate.longitude
                )
            )
            calculateRoutes(userLocation: userLocation)
        }
    }

    func setTransportMode(_ newMode: PlaceTransportMode, userLocation: CLLocation?) {
        transportMode = newMode
        routeOptions = []
        selectedRouteID = nil
        calculateRoutes(userLocation: userLocation)
    }

    func toggleAvoidTolls(userLocation: CLLocation?) {
        avoidTolls.toggle()
        calculateRoutes(userLocation: userLocation)
    }

    func toggleAvoidHighways(userLocation: CLLocation?) {
        avoidHighways.toggle()
        calculateRoutes(userLocation: userLocation)
    }

    func selectRoute(id: String) {
        guard routeOptions.contains(where: { $0.id == id }) else { return }
        selectedRouteID = id
    }

    func calculateRoutes(userLocation: CLLocation?) {
        routeTask?.cancel()
        guard let dest = destination else { return }
        guard let originCoord = customOrigin?.coordinate ?? userLocation?.coordinate else {
            routeOptions = []
            selectedRouteID = nil
            routeError = RoutingError.noGPS.localizedDescription
            isLoadingRoutes = false
            return
        }

        let currentMode = transportMode
        let activeProvider = provider(for: currentMode)
        let tolls = avoidTolls
        let highways = avoidHighways

        isLoadingRoutes = true
        routeError = nil

        routeTask = Task { [weak self] in
            guard let self else { return }
            do {
                let routes = try await activeProvider.calculateRoutes(
                    from: originCoord,
                    to: dest.coordinate,
                    mode: currentMode,
                    avoidTolls: tolls,
                    avoidHighways: highways,
                    alternates: true
                )
                guard !Task.isCancelled else { return }
                self.isLoadingRoutes = false
                let deduped = Self.deduplicateRoutes(routes)
                self.routeOptions = deduped
                self.selectedRouteID = deduped.first?.id
                if let fastest = deduped.first {
                    self.modeETAs[currentMode] = Self.formatDuration(fastest.expectedTravelTime)
                } else {
                    self.routeError = RoutingError.noRouteFound.localizedDescription
                }
            } catch {
                guard !Task.isCancelled else { return }
                self.isLoadingRoutes = false
                self.routeOptions = []
                self.selectedRouteID = nil
                // Never silently fall back from motorcycle to automobile routing
                self.routeError = error.localizedDescription
            }
        }
    }

    // MARK: - Flow A & B: Unified Active Navigation Start

    func startNavigationFromPreview(band: Band?, model: AppModel) {
        guard let route = selectedRoute else {
            routeError = RoutingError.noRouteFound.localizedDescription
            return
        }
        beginSession(with: route, band: band, model: model)
    }

    func startDirectNavigation(destination: MapPlaceResult, userLocation: CLLocation?, band: Band?, model: AppModel) {
        routeTask?.cancel()
        self.destination = destination
        self.customOrigin = nil

        guard let originCoord = userLocation?.coordinate else {
            self.routeError = RoutingError.noGPS.localizedDescription
            return
        }

        let currentMode = transportMode
        let activeProvider = provider(for: currentMode)
        let tolls = avoidTolls
        let highways = avoidHighways

        mode = .calculatingRoute
        routeError = nil
        isLoadingRoutes = true

        routeTask = Task { [weak self] in
            guard let self else { return }
            do {
                let routes = try await activeProvider.calculateRoutes(
                    from: originCoord,
                    to: destination.coordinate,
                    mode: currentMode,
                    avoidTolls: tolls,
                    avoidHighways: highways,
                    alternates: false
                )
                guard !Task.isCancelled else { return }
                self.isLoadingRoutes = false
                guard let route = routes.first else {
                    self.mode = .placeDetail
                    self.routeError = RoutingError.noRouteFound.localizedDescription
                    return
                }
                self.routeOptions = [route]
                self.selectedRouteID = route.id
                self.beginSession(with: route, band: band, model: model)
            } catch {
                guard !Task.isCancelled else { return }
                self.isLoadingRoutes = false
                self.mode = .placeDetail
                self.routeError = error.localizedDescription
            }
        }
    }

    // MARK: - Live GPS Progress & Auto-Reroute

    func updateProgress(with userLocation: CLLocation, band: Band?, model: AppModel) {
        guard mode == .activeNavigation, let route = activeRoute else { return }
        guard userLocation.horizontalAccuracy >= 0, userLocation.horizontalAccuracy <= 100 else { return }

        if let dest = destination {
            let destLoc = CLLocation(latitude: dest.coordinate.latitude, longitude: dest.coordinate.longitude)
            let distToDest = userLocation.distance(from: destLoc)
            if distToDest <= Self.arrivalThresholdMeters {
                mode = .arrived
                remainingDistance = 0
                remainingTime = 0
                let msg = WatchNotificationFormatter.formatEvent(
                    key: "arrived-\(dest.id)",
                    line1: "Đã đến nơi",
                    line2: dest.name
                )
                sendWatchAlert(key: msg.key, title: msg.title, body: msg.body, band: band, model: model)
                return
            }
            if distToDest <= 150 {
                let msg = WatchNotificationFormatter.formatEvent(
                    key: "approaching-\(dest.id)",
                    line1: WatchNotificationFormatter.formatWatchDistance(distToDest),
                    line2: "Sắp đến nơi",
                    line3: dest.name
                )
                sendWatchAlert(key: msg.key, title: msg.title, body: msg.body, band: band, model: model)
            }
        }

        // Compute remaining distance directly from live GPS to maneuver end coordinate (never maneuver.length)
        let maneuvers = route.maneuvers
        if !maneuvers.isEmpty {
            let clamped = min(currentStepIndex, maneuvers.count - 1)
            let current = maneuvers[clamped]
            let endLoc = CLLocation(latitude: current.endCoordinate.latitude, longitude: current.endCoordinate.longitude)
            let distToTurn = userLocation.distance(from: endLoc)
            distanceToNextTurn = distToTurn

            if distToTurn < Self.stepAdvanceMeters && clamped + 1 < maneuvers.count {
                currentStepIndex = clamped + 1
            }

            let activeIdx = min(currentStepIndex, maneuvers.count - 1)
            let active = maneuvers[activeIdx]
            if let alert = alertEngine.evaluateTurn(
                stepIndex: activeIdx,
                rawInstruction: active.instruction,
                distanceMeters: distToTurn,
                speedMetersPerSecond: userLocation.speed
            ) {
                sendWatchAlert(key: alert.key, title: alert.title, body: alert.body, band: band, model: model)
            }
        }

        // Off-route detection
        let closestDist = Self.minimumDistance(from: userLocation.coordinate, to: route.polyline)
        if closestDist > Self.offRouteThresholdMeters {
            offRouteCount += 1
            if offRouteCount >= 3 && !isRerouting {
                triggerReroute(from: userLocation, routeMode: route.transportMode, band: band, model: model)
            }
        } else {
            offRouteCount = 0
        }

        if let dest = destination {
            let directRemaining = userLocation.distance(from: CLLocation(latitude: dest.coordinate.latitude, longitude: dest.coordinate.longitude))
            remainingDistance = max(directRemaining, min(remainingDistance > 0 ? remainingDistance : route.distanceMeters, route.distanceMeters))
            let ratio = route.distanceMeters > 0 ? min(remainingDistance / route.distanceMeters, 1.0) : 0
            remainingTime = route.expectedTravelTime * ratio
        }
    }

    func exitRoutePreview(returnToDetail: Bool) {
        routeTask?.cancel()
        isLoadingRoutes = false
        routeOptions = []
        selectedRouteID = nil
        routeError = nil
        customOrigin = nil
        mode = returnToDetail ? .placeDetail : .exploring
    }

    func stopNavigation() {
        routeTask?.cancel()
        rerouteTask?.cancel()
        activeRoute = nil
        routeOptions = []
        currentStepIndex = 0
        distanceToNextTurn = 0
        remainingDistance = 0
        remainingTime = 0
        isRerouting = false
        offRouteCount = 0
        lastAlertKey = nil
        watchNotificationStatus = nil
        alertEngine.reset()
        mode = .exploring
    }

    // MARK: - Saved Trips

    func toggleSaveCurrentTrip() {
        guard let dest = destination else { return }
        if let idx = savedTrips.firstIndex(where: {
            $0.destinationName == dest.name &&
            abs($0.destinationLatitude - dest.coordinate.latitude) < 0.0002 &&
            abs($0.destinationLongitude - dest.coordinate.longitude) < 0.0002
        }) {
            savedTrips.remove(at: idx)
        } else {
            savedTrips.insert(
                SavedTrip(
                    id: UUID().uuidString,
                    destinationName: dest.name,
                    destinationLatitude: dest.coordinate.latitude,
                    destinationLongitude: dest.coordinate.longitude,
                    transportMode: transportMode.rawValue,
                    savedAt: Date()
                ),
                at: 0
            )
        }
        saveTrips()
    }

    // MARK: - Private Helpers

    private func beginSession(with route: NormalizedRoute, band: Band?, model: AppModel) {
        activeRoute = route
        currentStepIndex = 0
        remainingDistance = route.distanceMeters
        remainingTime = route.expectedTravelTime
        distanceToNextTurn = route.maneuvers.first?.distanceMeters ?? route.distanceMeters
        isRerouting = false
        offRouteCount = 0
        lastAlertKey = nil
        alertEngine.reset()
        mode = .activeNavigation

        let startMsg = WatchNotificationFormatter.formatEvent(
            key: "start-\(route.id)",
            line1: Self.formatDuration(route.expectedTravelTime),
            line2: "Bắt đầu đi",
            line3: destination?.name ?? "Điểm đến"
        )
        sendWatchAlert(key: startMsg.key, title: startMsg.title, body: startMsg.body, band: band, model: model)
    }

    /// Rerouting strictly keeps the exact same provider & transport mode (never falls back to automobile).
    private func triggerReroute(from userLocation: CLLocation, routeMode: PlaceTransportMode, band: Band?, model: AppModel) {
        guard let dest = destination else { return }
        isRerouting = true
        let activeProvider = provider(for: routeMode)
        let offMsg = WatchNotificationFormatter.formatEvent(
            key: "offroute-\(Int(Date().timeIntervalSince1970 / 30))",
            line1: "Đi sai đường",
            line2: "Đang tính lại"
        )
        sendWatchAlert(key: offMsg.key, title: offMsg.title, body: offMsg.body, band: band, model: model)

        rerouteTask?.cancel()
        rerouteTask = Task { [weak self] in
            guard let self else { return }
            do {
                let routes = try await activeProvider.calculateRoutes(
                    from: userLocation.coordinate,
                    to: dest.coordinate,
                    mode: routeMode,
                    avoidTolls: self.avoidTolls,
                    avoidHighways: self.avoidHighways,
                    alternates: false
                )
                guard !Task.isCancelled else { return }
                self.isRerouting = false
                if let newRoute = routes.first {
                    self.activeRoute = newRoute
                    self.currentStepIndex = 0
                    self.remainingDistance = newRoute.distanceMeters
                    self.remainingTime = newRoute.expectedTravelTime
                    self.offRouteCount = 0
                    self.alertEngine.reset()
                    let rerouteMsg = WatchNotificationFormatter.formatEvent(
                        key: "rerouted-\(Int(Date().timeIntervalSince1970 / 20))",
                        line1: Self.formatDuration(newRoute.expectedTravelTime),
                        line2: "Lộ trình mới",
                        line3: Self.formatDistance(newRoute.distanceMeters)
                    )
                    self.sendWatchAlert(key: rerouteMsg.key, title: rerouteMsg.title, body: rerouteMsg.body, band: band, model: model)
                }
            } catch {
                guard !Task.isCancelled else { return }
                self.isRerouting = false
                self.routeError = "Không thể tính lại lộ trình (\(error.localizedDescription)). Đang giữ tuyến hiện tại."
            }
        }
    }

    private func sendWatchAlert(key: String, title: String, body: String, band: Band?, model: AppModel) {
        guard mode == .activeNavigation || mode == .arrived else { return }
        guard key != lastAlertKey else { return }
        lastAlertKey = key

        guard let band else {
            watchNotificationStatus = "Chưa kết nối đồng hồ"
            return
        }
        guard !model.link.phase.isBusy else {
            watchNotificationStatus = "Đồng hồ đang bận"
            return
        }
        model.notify(band, title: title, body: body)
        watchNotificationStatus = "Đã gửi đến \(band.shortName)"
    }

    private func loadSavedTrips() {
        if let data = UserDefaults.standard.data(forKey: Self.savedTripsKey),
           let decoded = try? JSONDecoder().decode([SavedTrip].self, from: data) {
            savedTrips = decoded
        }
    }

    private func saveTrips() {
        if let encoded = try? JSONEncoder().encode(savedTrips) {
            UserDefaults.standard.set(encoded, forKey: Self.savedTripsKey)
        }
    }

    // MARK: - Formatting & Geometry

    static func formatDistance(_ meters: CLLocationDistance) -> String {
        if meters < 1000 {
            return String(format: "%.0f m", max(meters, 0))
        }
        return String(format: "%.1f km", meters / 1000)
    }

    static func formatDuration(_ seconds: TimeInterval) -> String {
        let minutes = max(1, Int((seconds / 60).rounded()))
        if minutes < 60 { return "\(minutes) phút" }
        let hours = minutes / 60
        let rem = minutes % 60
        return rem == 0 ? "\(hours) giờ" : "\(hours) giờ \(rem) phút"
    }

    static func formatArrival(in seconds: TimeInterval) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: Date().addingTimeInterval(seconds))
    }

    nonisolated static func midpoint(of polyline: MKPolyline) -> CLLocationCoordinate2D {
        coordinate(on: polyline, atFraction: 0.5)
    }

    nonisolated static func coordinate(on polyline: MKPolyline, atFraction fraction: Double) -> CLLocationCoordinate2D {
        let count = polyline.pointCount
        guard count > 0 else { return CLLocationCoordinate2D() }
        let idx = min(max(Int(Double(count - 1) * fraction), 0), count - 1)
        return polyline.points()[idx].coordinate
    }

    private static func deduplicateRoutes(_ options: [NormalizedRoute]) -> [NormalizedRoute] {
        var kept: [NormalizedRoute] = []
        for candidate in options {
            let isDuplicate = kept.contains { existing in
                let maxDist = max(existing.distanceMeters, candidate.distanceMeters)
                guard maxDist > 0 else { return true }
                let distRatio = abs(existing.distanceMeters - candidate.distanceMeters) / maxDist
                guard distRatio < 0.05 else { return false }

                let pairs = min(existing.sampledPoints.count, candidate.sampledPoints.count)
                guard pairs > 0 else { return false }
                var totalSep: CLLocationDistance = 0
                for i in 0..<pairs {
                    let a = MKMapPoint(existing.sampledPoints[i])
                    let b = MKMapPoint(candidate.sampledPoints[i])
                    totalSep += a.distance(to: b)
                }
                return (totalSep / Double(pairs)) < 60
            }
            if !isDuplicate {
                kept.append(candidate)
            }
        }
        return kept
    }

    func computeETALabelPlacements(visibleSpan: MKCoordinateSpan?) -> [ETALabelPlacement] {
        guard let selected = selectedRoute else { return [] }
        let latThreshold = max((visibleSpan?.latitudeDelta ?? 0.03) * 0.085, 0.0008)
        let lonThreshold = max((visibleSpan?.longitudeDelta ?? 0.03) * 0.19, 0.0014)

        var placed: [ETALabelPlacement] = []
        placed.append(ETALabelPlacement(route: selected, coordinate: Self.midpoint(of: selected.polyline), isSelected: true))

        let candidateFractions: [Double] = [0.5, 0.35, 0.65, 0.25, 0.75]
        for alt in alternativeRoutes {
            var chosen: CLLocationCoordinate2D?
            for frac in candidateFractions {
                let candidate = Self.coordinate(on: alt.polyline, atFraction: frac)
                let collides = placed.contains { existing in
                    abs(existing.coordinate.latitude - candidate.latitude) < latThreshold &&
                    abs(existing.coordinate.longitude - candidate.longitude) < lonThreshold
                }
                if !collides {
                    chosen = candidate
                    break
                }
            }
            if let chosen {
                placed.append(ETALabelPlacement(route: alt, coordinate: chosen, isSelected: false))
            }
        }
        return placed
    }

    private static func minimumDistance(from coord: CLLocationCoordinate2D, to polyline: MKPolyline) -> CLLocationDistance {
        let count = polyline.pointCount
        guard count > 0 else { return 0 }
        let userPoint = MKMapPoint(coord)
        let points = polyline.points()
        var best = CLLocationDistance.greatestFiniteMagnitude
        let step = max(1, count / 120)
        var i = 0
        while i < count {
            let d = userPoint.distance(to: points[i])
            if d < best { best = d }
            i += step
        }
        return best
    }
}

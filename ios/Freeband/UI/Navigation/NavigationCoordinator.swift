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
    let option: RouteOption
    let coordinate: CLLocationCoordinate2D
    let isSelected: Bool
    var id: String { option.id }
}

enum RouteTimeOption: Equatable {
    case now
    case departAt(Date)
    case arriveBy(Date)
}

/// Stable wrapper around `MKRoute` so SwiftUI `ForEach` never relies on fragile array offsets.
struct RouteOption: Identifiable {
    let id: String
    let route: MKRoute
    let polylinePoints: [CLLocationCoordinate2D]

    init(route: MKRoute) {
        let start = route.polyline.pointCount > 0 ? route.polyline.points()[0].coordinate : CLLocationCoordinate2D()
        let mid = NavigationCoordinator.midpoint(of: route.polyline)
        let end = route.polyline.pointCount > 0 ? route.polyline.points()[route.polyline.pointCount - 1].coordinate : CLLocationCoordinate2D()
        self.id = String(
            format: "%.0f-%.0f-%.4f,%.4f-%.4f,%.4f-%.4f,%.4f",
            route.distance, route.expectedTravelTime,
            start.latitude, start.longitude,
            mid.latitude, mid.longitude,
            end.latitude, end.longitude
        )
        self.route = route
        self.polylinePoints = Self.samplePoints(from: route.polyline, count: 9)
    }

    private static func samplePoints(from polyline: MKPolyline, count: Int) -> [CLLocationCoordinate2D] {
        let total = polyline.pointCount
        guard total > 0 else { return [] }
        let pts = polyline.points()
        return (0..<count).map { i in
            let idx = min(total - 1, Int(Double(i) / Double(max(count - 1, 1)) * Double(total - 1)))
            return pts[idx].coordinate
        }
    }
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
/// Active Navigation session, GPS progress tracking, auto-reroute, and deduplicated
/// smartwatch notifications on Redmi Watch 5 Active (via existing `AppModel.notify`).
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

    @Published private(set) var routeOptions: [RouteOption] = []
    @Published var selectedRouteID: String?
    @Published private(set) var isLoadingRoutes = false
    @Published var routeError: String?
    @Published private(set) var modeETAs: [PlaceTransportMode: String] = [:]
    @Published private(set) var unavailableModes: Set<PlaceTransportMode> = []
    @Published var timeOption: RouteTimeOption = .now
    @Published private(set) var routeRequestGeneration: Int = 0
    @Published private(set) var committedRouteGeneration: Int = 0

    // Active navigation progress
    @Published private(set) var activeRoute: MKRoute?
    @Published private(set) var currentStepIndex: Int = 0
    @Published private(set) var distanceToNextTurn: CLLocationDistance = 0
    @Published private(set) var remainingDistance: CLLocationDistance = 0
    @Published private(set) var remainingTime: TimeInterval = 0
    @Published private(set) var isRerouting = false
    @Published private(set) var watchNotificationStatus: String?

    // Saved trips (separate from saved places)
    @Published private(set) var savedTrips: [SavedTrip] = []

    /// Alert engine for Redmi Watch 5 Active.
    let alertEngine = WatchNavigationAlertEngine()

    private var routeTask: Task<Void, Never>?
    private var etaPrefetchTask: Task<Void, Never>?
    private var rerouteTask: Task<Void, Never>?
    private var activeDirections: MKDirections?
    private var etaDirections: [MKDirections] = []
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

    var selectedRouteOption: RouteOption? {
        if let id = selectedRouteID, let match = routeOptions.first(where: { $0.id == id }) {
            return match
        }
        return routeOptions.first
    }

    var selectedRoute: MKRoute? {
        selectedRouteOption?.route
    }

    var alternativeRouteOptions: [RouteOption] {
        guard let selectedID = selectedRouteOption?.id else { return [] }
        return routeOptions.filter { $0.id != selectedID }
    }

    var isSelectedRouteRecommended: Bool {
        selectedRouteOption?.id == routeOptions.first?.id
    }

    var currentStep: MKRoute.Step? {
        guard let steps = activeRoute?.steps, steps.indices.contains(currentStepIndex) else { return nil }
        return steps[currentStepIndex]
    }

    var nextStep: MKRoute.Step? {
        guard let steps = activeRoute?.steps else { return nil }
        let idx = currentStepIndex + 1
        guard steps.indices.contains(idx) else { return nil }
        return steps[idx]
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

    // MARK: - Flow A: Route Preview

    func enterRoutePreview(destination: MapPlaceResult, userLocation: CLLocation?) {
        self.destination = destination
        self.customOrigin = nil
        self.mode = .routePreview
        self.modeETAs = [:]
        calculateRoutes(userLocation: userLocation)
        prefetchModeETAs(userLocation: userLocation)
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
        prefetchModeETAs(userLocation: userLocation)
    }

    func updateOrigin(_ origin: MapPlaceResult?, userLocation: CLLocation?) {
        customOrigin = origin
        modeETAs = [:]
        unavailableModes = []
        calculateRoutes(userLocation: userLocation)
        prefetchModeETAs(userLocation: userLocation)
    }

    func updateDestination(_ newDestination: MapPlaceResult, userLocation: CLLocation?) {
        destination = newDestination
        modeETAs = [:]
        unavailableModes = []
        calculateRoutes(userLocation: userLocation)
        prefetchModeETAs(userLocation: userLocation)
    }

    func swapEndpoints(userLocation: CLLocation?) {
        guard let currentDest = destination else { return }
        modeETAs = [:]
        unavailableModes = []
        if let origin = customOrigin {
            customOrigin = currentDest
            destination = origin
            calculateRoutes(userLocation: userLocation)
            prefetchModeETAs(userLocation: userLocation)
        } else if let gps = userLocation,
                  CLLocationCoordinate2DIsValid(gps.coordinate),
                  gps.horizontalAccuracy >= 0 {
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
            prefetchModeETAs(userLocation: userLocation)
        } else {
            routeError = "Cần vị trí GPS hợp lệ để đảo chiều điểm xuất phát."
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
        modeETAs[.automobile] = nil
        calculateRoutes(userLocation: userLocation)
    }

    func toggleAvoidHighways(userLocation: CLLocation?) {
        avoidHighways.toggle()
        modeETAs[.automobile] = nil
        calculateRoutes(userLocation: userLocation)
    }

    func setTimeOption(_ option: RouteTimeOption, userLocation: CLLocation?) {
        timeOption = option
        modeETAs = [:]
        unavailableModes = []
        calculateRoutes(userLocation: userLocation)
        prefetchModeETAs(userLocation: userLocation)
    }

    func selectRoute(id: String) {
        guard routeOptions.contains(where: { $0.id == id }) else { return }
        selectedRouteID = id
    }

    /// Selects the closest route polyline to a tapped map coordinate using projected segment distance.
    func selectNearestRoute(to coordinate: CLLocationCoordinate2D, visibleSpan: MKCoordinateSpan?) {
        guard routeOptions.count > 1, CLLocationCoordinate2DIsValid(coordinate) else { return }
        let spanMeters = max((visibleSpan?.latitudeDelta ?? 0.03) * 111_320, 400)
        let maxTapDistance = min(max(spanMeters * 0.045, 35), 450)

        var bestOption: RouteOption?
        var bestDistance = CLLocationDistance.greatestFiniteMagnitude
        for option in routeOptions {
            let d = Self.minimumSegmentDistance(from: coordinate, to: option.route.polyline)
            if d < bestDistance {
                bestDistance = d
                bestOption = option
            }
        }
        if let bestOption, bestDistance <= maxTapDistance {
            selectedRouteID = bestOption.id
        }
    }

    /// Pre-fetches lightweight ETAs for non-active transport modes so mode chips show live estimates.
    private func prefetchModeETAs(userLocation: CLLocation?) {
        etaPrefetchTask?.cancel()
        etaDirections.forEach { $0.cancel() }
        etaDirections = []

        guard let dest = destination,
              CLLocationCoordinate2DIsValid(dest.coordinate),
              let originCoord = resolvedOriginCoordinate(userLocation: userLocation) else {
            return
        }
        let gen = routeRequestGeneration
        let activeMode = transportMode
        let otherModes = PlaceTransportMode.allCases.filter { $0 != activeMode }

        var directionsByMode: [(PlaceTransportMode, MKDirections)] = []
        for mode in otherModes {
            let req = makeRequest(origin: originCoord, destination: dest.coordinate, mode: mode, alternates: false)
            directionsByMode.append((mode, MKDirections(request: req)))
        }
        etaDirections = directionsByMode.map(\.1)

        etaPrefetchTask = Task { [weak self] in
            guard let self else { return }
            // Debounce rapid endpoint edits before issuing parallel ETA requests
            try? await Task.sleep(for: .milliseconds(180))
            guard !Task.isCancelled, gen == self.routeRequestGeneration else { return }

            await withTaskGroup(of: (PlaceTransportMode, String?, Bool).self) { group in
                for (mode, directions) in directionsByMode {
                    group.addTask {
                        do {
                            let eta = try await directions.calculateETA()
                            return (mode, Self.formatDuration(eta.expectedTravelTime), false)
                        } catch {
                            return (mode, nil, true)
                        }
                    }
                }
                for await (mode, formatted, failed) in group {
                    guard !Task.isCancelled, gen == self.routeRequestGeneration else { return }
                    if let formatted {
                        self.modeETAs[mode] = formatted
                        self.unavailableModes.remove(mode)
                    } else if failed {
                        self.unavailableModes.insert(mode)
                    }
                }
            }
        }
    }

    private func resolvedOriginCoordinate(userLocation: CLLocation?) -> CLLocationCoordinate2D? {
        if let origin = customOrigin {
            return CLLocationCoordinate2DIsValid(origin.coordinate) ? origin.coordinate : nil
        }
        guard let gps = userLocation,
              CLLocationCoordinate2DIsValid(gps.coordinate),
              gps.horizontalAccuracy >= 0,
              gps.horizontalAccuracy <= 1500,
              abs(gps.timestamp.timeIntervalSinceNow) <= 300 else {
            return nil
        }
        return gps.coordinate
    }

    func isOriginFarFromUser(_ userLocation: CLLocation?, thresholdMeters: CLLocationDistance = 300) -> Bool {
        guard let origin = customOrigin else { return false }
        guard let gps = userLocation,
              CLLocationCoordinate2DIsValid(gps.coordinate),
              gps.horizontalAccuracy >= 0 else {
            return true
        }
        let originLoc = CLLocation(latitude: origin.coordinate.latitude, longitude: origin.coordinate.longitude)
        return gps.distance(from: originLoc) > thresholdMeters
    }

    func calculateRoutes(userLocation: CLLocation?) {
        routeTask?.cancel()
        activeDirections?.cancel()
        activeDirections = nil
        routeRequestGeneration += 1
        let gen = routeRequestGeneration

        guard let dest = destination, CLLocationCoordinate2DIsValid(dest.coordinate) else {
            routeOptions = []
            selectedRouteID = nil
            routeError = "Tọa độ điểm đến không hợp lệ."
            isLoadingRoutes = false
            return
        }
        guard let originCoord = resolvedOriginCoordinate(userLocation: userLocation) else {
            routeOptions = []
            selectedRouteID = nil
            routeError = "Cần vị trí GPS hợp lệ để tính tuyến đường."
            isLoadingRoutes = false
            return
        }

        let currentMode = transportMode
        let request = makeRequest(origin: originCoord, destination: dest.coordinate, mode: currentMode, alternates: true)
        let directions = MKDirections(request: request)
        activeDirections = directions

        isLoadingRoutes = true
        routeError = nil

        routeTask = Task { [weak self] in
            guard let self else { return }
            do {
                let response = try await directions.calculate()
                guard !Task.isCancelled, gen == self.routeRequestGeneration else { return }
                self.isLoadingRoutes = false
                let sorted = response.routes.sorted { $0.expectedTravelTime < $1.expectedTravelTime }
                let deduped = Self.deduplicateRoutes(sorted.map(RouteOption.init))
                self.routeOptions = deduped
                self.selectedRouteID = deduped.first?.id
                if let fastest = deduped.first?.route {
                    self.modeETAs[currentMode] = Self.formatDuration(fastest.expectedTravelTime)
                    self.unavailableModes.remove(currentMode)
                    self.committedRouteGeneration = gen
                } else {
                    self.routeError = currentMode == .transit
                        ? "Phương tiện công cộng chưa khả dụng cho tuyến đường này."
                        : "Không tìm thấy tuyến đường khả dụng."
                }
            } catch {
                guard !Task.isCancelled, gen == self.routeRequestGeneration else { return }
                self.isLoadingRoutes = false
                self.routeOptions = []
                self.selectedRouteID = nil
                self.unavailableModes.insert(currentMode)
                self.routeError = currentMode == .transit
                    ? "Phương tiện công cộng chưa khả dụng cho khu vực này."
                    : "Không thể tính tuyến đường cho phương tiện này."
            }
        }
    }

    // MARK: - Flow A & B: Unified Active Navigation Start

    /// Flow A: starts navigation using the exact route selected in Route Preview (no recalculation).
    func startNavigationFromPreview(band: Band?, model: AppModel) {
        guard let route = selectedRoute else {
            routeError = "Chưa có tuyến đường để bắt đầu."
            return
        }
        beginSession(with: route, band: band, model: model)
    }

    /// Flow B: skips Route Preview, computes the recommended route, and starts Active Navigation.
    func startDirectNavigation(destination: MapPlaceResult, userLocation: CLLocation?, band: Band?, model: AppModel) {
        routeTask?.cancel()
        self.destination = destination
        self.customOrigin = nil

        guard let originCoord = userLocation?.coordinate else {
            self.routeError = "Chưa có vị trí GPS hợp lệ để bắt đầu dẫn đường."
            return
        }

        mode = .calculatingRoute
        routeError = nil
        isLoadingRoutes = true

        let request = makeRequest(origin: originCoord, destination: destination.coordinate, mode: transportMode, alternates: false)
        routeTask = Task { [weak self] in
            guard let self else { return }
            do {
                let response = try await MKDirections(request: request).calculate()
                guard !Task.isCancelled else { return }
                self.isLoadingRoutes = false
                guard let route = response.routes.first else {
                    self.mode = .placeDetail
                    self.routeError = "Không tìm thấy tuyến đường đến địa điểm này."
                    return
                }
                let option = RouteOption(route: route)
                self.routeOptions = [option]
                self.selectedRouteID = option.id
                self.beginSession(with: route, band: band, model: model)
            } catch {
                guard !Task.isCancelled else { return }
                self.isLoadingRoutes = false
                self.mode = .placeDetail
                self.routeError = "Không thể tính tuyến đường. Vui lòng thử lại."
            }
        }
    }

    // MARK: - Live GPS Progress & Auto-Reroute

    func updateProgress(with userLocation: CLLocation, band: Band?, model: AppModel) {
        guard mode == .activeNavigation, let route = activeRoute else { return }
        guard userLocation.horizontalAccuracy >= 0, userLocation.horizontalAccuracy <= 100 else { return }

        // Check arrival at destination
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

        // Advance maneuvers along steps and fire speed-compensated Redmi Watch 5 Active alerts
        let steps = route.steps.filter { !$0.instructions.isEmpty }
        if !steps.isEmpty {
            let clamped = min(currentStepIndex, steps.count - 1)
            let step = steps[clamped]
            let stepEnd = Self.coordinate(atEndOf: step.polyline)
            let distToStepEnd = userLocation.distance(from: CLLocation(latitude: stepEnd.latitude, longitude: stepEnd.longitude))
            distanceToNextTurn = distToStepEnd

            if distToStepEnd < Self.stepAdvanceMeters && clamped + 1 < steps.count {
                currentStepIndex = clamped + 1
            }

            let activeIdx = min(currentStepIndex, steps.count - 1)
            let active = steps[activeIdx]
            if let alert = alertEngine.evaluateTurn(
                stepIndex: activeIdx,
                rawInstruction: active.instructions,
                distanceMeters: distToStepEnd,
                speedMetersPerSecond: userLocation.speed
            ) {
                sendWatchAlert(key: alert.key, title: alert.title, body: alert.body, band: band, model: model)
            }
        }

        // Estimate remaining distance & time proportionally from route polyline distance
        let closestDist = Self.minimumDistance(from: userLocation.coordinate, to: route.polyline)
        if closestDist > Self.offRouteThresholdMeters {
            offRouteCount += 1
            if offRouteCount >= 3 && !isRerouting {
                triggerReroute(from: userLocation, band: band, model: model)
            }
        } else {
            offRouteCount = 0
        }

        if let dest = destination {
            let directRemaining = userLocation.distance(from: CLLocation(latitude: dest.coordinate.latitude, longitude: dest.coordinate.longitude))
            remainingDistance = max(directRemaining, min(remainingDistance > 0 ? remainingDistance : route.distance, route.distance))
            let ratio = route.distance > 0 ? min(remainingDistance / route.distance, 1.0) : 0
            remainingTime = route.expectedTravelTime * ratio
        }
    }

    func exitRoutePreview(returnToDetail: Bool) {
        routeTask?.cancel()
        activeDirections?.cancel()
        activeDirections = nil
        etaPrefetchTask?.cancel()
        etaDirections.forEach { $0.cancel() }
        etaDirections = []
        routeRequestGeneration += 1
        isLoadingRoutes = false
        routeOptions = []
        selectedRouteID = nil
        routeError = nil
        customOrigin = nil
        modeETAs = [:]
        unavailableModes = []
        timeOption = .now
        mode = returnToDetail ? .placeDetail : .exploring
    }

    func stopNavigation() {
        routeTask?.cancel()
        activeDirections?.cancel()
        activeDirections = nil
        etaPrefetchTask?.cancel()
        etaDirections.forEach { $0.cancel() }
        etaDirections = []
        rerouteTask?.cancel()
        routeRequestGeneration += 1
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

    private func beginSession(with route: MKRoute, band: Band?, model: AppModel) {
        activeRoute = route
        currentStepIndex = 0
        remainingDistance = route.distance
        remainingTime = route.expectedTravelTime
        distanceToNextTurn = route.steps.first(where: { !$0.instructions.isEmpty })?.distance ?? route.distance
        isRerouting = false
        offRouteCount = 0
        lastAlertKey = nil
        alertEngine.reset()
        mode = .activeNavigation

        let startMsg = WatchNotificationFormatter.formatEvent(
            key: "start-\(route.distance)",
            line1: Self.formatDuration(route.expectedTravelTime),
            line2: "Bắt đầu đi",
            line3: destination?.name ?? "Điểm đến"
        )
        sendWatchAlert(key: startMsg.key, title: startMsg.title, body: startMsg.body, band: band, model: model)
    }

    private func triggerReroute(from userLocation: CLLocation, band: Band?, model: AppModel) {
        guard let dest = destination else { return }
        isRerouting = true
        sendWatchAlert(
            key: "offroute-\(Int(Date().timeIntervalSince1970 / 30))",
            title: "Đi sai đường",
            body: "Đang tính lại tuyến đường...",
            band: band,
            model: model
        )

        rerouteTask?.cancel()
        let request = makeRequest(origin: userLocation.coordinate, destination: dest.coordinate, mode: transportMode, alternates: false)
        rerouteTask = Task { [weak self] in
            guard let self else { return }
            do {
                let response = try await MKDirections(request: request).calculate()
                guard !Task.isCancelled else { return }
                self.isRerouting = false
                if let newRoute = response.routes.first {
                    self.activeRoute = newRoute
                    self.currentStepIndex = 0
                    self.remainingDistance = newRoute.distance
                    self.remainingTime = newRoute.expectedTravelTime
                    self.offRouteCount = 0
                    self.alertEngine.reset()
                    let rerouteMsg = WatchNotificationFormatter.formatEvent(
                        key: "rerouted-\(Int(Date().timeIntervalSince1970 / 20))",
                        line1: Self.formatDuration(newRoute.expectedTravelTime),
                        line2: "Lộ trình mới",
                        line3: Self.formatDistance(newRoute.distance)
                    )
                    self.sendWatchAlert(key: rerouteMsg.key, title: rerouteMsg.title, body: rerouteMsg.body, band: band, model: model)
                }
            } catch {
                guard !Task.isCancelled else { return }
                self.isRerouting = false
            }
        }
    }

    private func makeRequest(
        origin: CLLocationCoordinate2D,
        destination: CLLocationCoordinate2D,
        mode: PlaceTransportMode,
        alternates: Bool
    ) -> MKDirections.Request {
        let request = MKDirections.Request()
        request.source = MKMapItem(placemark: MKPlacemark(coordinate: origin))
        request.destination = MKMapItem(placemark: MKPlacemark(coordinate: destination))
        request.transportType = mode.mkType
        request.requestsAlternateRoutes = alternates
        if mode == .automobile {
            request.tollPreference = avoidTolls ? .avoid : .any
            request.highwayPreference = avoidHighways ? .avoid : .any
        }
        switch timeOption {
        case .now:
            break
        case .departAt(let date):
            request.departureDate = date
        case .arriveBy(let date):
            request.arrivalDate = date
        }
        return request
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

    var shareJourneyText: String {
        let originName = customOrigin?.name ?? "Vị trí của bạn"
        let destName = destination?.name ?? "Điểm đến"
        let routeSummary: String
        if let route = selectedRoute {
            routeSummary = "\(Self.formatDuration(route.expectedTravelTime)) (\(Self.formatDistance(route.distance)))"
        } else {
            routeSummary = transportMode.title
        }
        var text = "Hành trình Freeband (\(transportMode.title)): \(originName) -> \(destName) • \(routeSummary)"
        if let dest = destination {
            let dLat = String(format: "%.6f", dest.coordinate.latitude)
            let dLon = String(format: "%.6f", dest.coordinate.longitude)
            if let origin = customOrigin {
                let sLat = String(format: "%.6f", origin.coordinate.latitude)
                let sLon = String(format: "%.6f", origin.coordinate.longitude)
                text += "\nhttps://maps.apple.com/?saddr=\(sLat),\(sLon)&daddr=\(dLat),\(dLon)"
            } else {
                text += "\nhttps://maps.apple.com/?daddr=\(dLat),\(dLon)"
            }
            text += "\n(Liên kết chỉ mở điểm đi/đến trên bản đồ; lộ trình thực tế có thể khác.)"
        }
        return text
    }

    // MARK: - Formatting & Geometry

    nonisolated static func formatDistance(_ meters: CLLocationDistance) -> String {
        if meters < 1000 {
            return String(format: "%.0f m", max(meters, 0))
        }
        return String(format: "%.1f km", meters / 1000)
    }

    nonisolated static func formatDuration(_ seconds: TimeInterval) -> String {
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

    /// Geometry-based route deduplication: never deduplicates by ETA alone.
    /// Two routes are treated as duplicates only when their total distance AND sampled polyline
    /// geometry are nearly identical (average separation < 60 m and distance delta < 5%).
    private static func deduplicateRoutes(_ options: [RouteOption]) -> [RouteOption] {
        var kept: [RouteOption] = []
        for candidate in options {
            let isDuplicate = kept.contains { existing in
                let maxDist = max(existing.route.distance, candidate.route.distance)
                guard maxDist > 0 else { return true }
                let distRatio = abs(existing.route.distance - candidate.route.distance) / maxDist
                guard distRatio < 0.05 else { return false }

                let pairs = min(existing.polylinePoints.count, candidate.polylinePoints.count)
                guard pairs > 0 else { return false }
                var totalSep: CLLocationDistance = 0
                for i in 0..<pairs {
                    let a = MKMapPoint(existing.polylinePoints[i])
                    let b = MKMapPoint(candidate.polylinePoints[i])
                    totalSep += a.distance(to: b)
                }
                let avgSep = totalSep / Double(pairs)
                return avgSep < 60
            }
            if !isDuplicate {
                kept.append(candidate)
            }
        }
        return kept
    }

    /// Picks non-overlapping ETA label coordinates across routes for the current visible map span.
    /// The selected route always gets priority; an alternate route tries multiple anchor points
    /// and hides ONLY its label (never the polyline) if all candidates collide.
    func computeETALabelPlacements(visibleSpan: MKCoordinateSpan?) -> [ETALabelPlacement] {
        guard let selected = selectedRouteOption else { return [] }
        let latThreshold = max((visibleSpan?.latitudeDelta ?? 0.03) * 0.085, 0.0008)
        let lonThreshold = max((visibleSpan?.longitudeDelta ?? 0.03) * 0.19, 0.0014)

        var placed: [ETALabelPlacement] = []
        let selectedCoord = Self.midpoint(of: selected.route.polyline)
        placed.append(ETALabelPlacement(option: selected, coordinate: selectedCoord, isSelected: true))

        let candidateFractions: [Double] = [0.5, 0.35, 0.65, 0.25, 0.75]
        for alt in alternativeRouteOptions {
            var chosen: CLLocationCoordinate2D?
            for frac in candidateFractions {
                let candidate = Self.coordinate(on: alt.route.polyline, atFraction: frac)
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
                placed.append(ETALabelPlacement(option: alt, coordinate: chosen, isSelected: false))
            }
        }
        return placed
    }

    private static func coordinate(atEndOf polyline: MKPolyline) -> CLLocationCoordinate2D {
        let count = polyline.pointCount
        guard count > 0 else { return CLLocationCoordinate2D() }
        return polyline.points()[count - 1].coordinate
    }

    private static func minimumDistance(from coord: CLLocationCoordinate2D, to polyline: MKPolyline) -> CLLocationDistance {
        let count = polyline.pointCount
        guard count > 0 else { return 0 }
        let userPoint = MKMapPoint(coord)
        let points = polyline.points()
        var best = CLLocationDistance.greatestFiniteMagnitude
        // Stride sampling keeps this fast even on long routes
        let step = max(1, count / 120)
        var i = 0
        while i < count {
            let d = userPoint.distance(to: points[i])
            if d < best { best = d }
            i += step
        }
        return best
    }

    /// Computes exact minimum distance from a coordinate to projected polyline segments in `MKMapPoint` space.
    private static func minimumSegmentDistance(from coord: CLLocationCoordinate2D, to polyline: MKPolyline) -> CLLocationDistance {
        let count = polyline.pointCount
        guard count > 0 else { return .greatestFiniteMagnitude }
        let p = MKMapPoint(coord)
        let pts = polyline.points()
        if count == 1 { return p.distance(to: pts[0]) }

        let step = max(1, count / 220)
        var best = CLLocationDistance.greatestFiniteMagnitude
        var i = 0
        while i + step < count {
            let d = distance(from: p, toSegmentStart: pts[i], end: pts[i + step])
            if d < best { best = d }
            i += step
        }
        if i < count - 1 {
            let d = distance(from: p, toSegmentStart: pts[i], end: pts[count - 1])
            if d < best { best = d }
        }
        return best
    }

    nonisolated static func distance(from p: MKMapPoint, toSegmentStart a: MKMapPoint, end b: MKMapPoint) -> CLLocationDistance {
        let dx = b.x - a.x
        let dy = b.y - a.y
        let lenSq = dx * dx + dy * dy
        guard lenSq > 0 else { return p.distance(to: a) }
        let t = max(0, min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / lenSq))
        let proj = MKMapPoint(x: a.x + t * dx, y: a.y + t * dy)
        return p.distance(to: proj)
    }
}

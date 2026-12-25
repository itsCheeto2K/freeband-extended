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
    static var isAnySessionActive = false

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
    @Published private(set) var displayedUserCoordinate: CLLocationCoordinate2D?
    @Published private(set) var lastMatchConfidence: RouteMatchConfidence = .low
    @Published private(set) var lastCrossTrackDistance: CLLocationDistance = 0
    @Published private(set) var distanceAlongActiveRoute: CLLocationDistance = 0

    // Saved trips (separate from saved places)
    @Published private(set) var savedTrips: [SavedTrip] = []

    /// Alert engine & opt-in diagnostic logger for Redmi Watch 5 Active.
    let alertEngine = WatchNavigationAlertEngine()
    let diagnostics = NavigationDiagnosticsLogger()

    private struct StepAnchor {
        let step: MKRoute.Step
        let anchor: ActionableManeuverAnchor
    }

    enum ReroutingState: String {
        case navigating = "NAVIGATING"
        case offRouteConfirmed = "OFF_ROUTE_CONFIRMED"
        case rerouting = "REROUTING"
        case routeCommitted = "ROUTE_COMMITTED"
        case reacquiringPosition = "REACQUIRING_POSITION"
    }

    @Published private(set) var reroutingState: ReroutingState = .navigating

    private var routeTask: Task<Void, Never>?
    private var etaPrefetchTask: Task<Void, Never>?
    private var rerouteTask: Task<Void, Never>?
    private var activeDirections: MKDirections?
    private var rerouteDirections: MKDirections?
    private var etaDirections: [MKDirections] = []
    private var lastAlertKey: String?
    private var offRouteCount = 0
    private var offRouteStartTime: Date?
    private var rerouteEpisodeID = 0
    private var emittedOffRouteEpisodes: Set<Int> = []
    private var rerouteStabilizeUntil: Date?
    private var lastValidGPSLocation: CLLocation?
    private var activeGeometryIndex: RouteGeometryIndex?
    private var stepAnchors: [StepAnchor] = []
    private var sequenceController = ManeuverSequenceController()
    private var lastMatchTimestamp: Date?
    private var pendingWatchAlert: ChronologicalPendingAlert?
    private var hasActiveDispatch = false
    var pendingAlertCount: Int { pendingWatchAlert == nil ? 0 : 1 }

    private static let savedTripsKey = "freeband.nav.savedTrips"
    private static let maxPendingRetries = 3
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

    var activeManeuver: ActionableManeuverAnchor? {
        sequenceController.activeAnchor
    }

    var upcomingManeuver: ActionableManeuverAnchor? {
        sequenceController.nextAnchor
    }

    var currentStep: MKRoute.Step? {
        guard stepAnchors.indices.contains(currentStepIndex) else { return nil }
        return stepAnchors[currentStepIndex].step
    }

    var nextStep: MKRoute.Step? {
        let idx = currentStepIndex + 1
        guard stepAnchors.indices.contains(idx) else { return nil }
        return stepAnchors[idx].step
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
        guard CLLocationCoordinate2DIsValid(userLocation.coordinate),
              userLocation.horizontalAccuracy >= 0,
              userLocation.horizontalAccuracy <= 120 else {
            diagnostics.record("GPS_REJECT", AlertSuppressionReason.invalidLocation.rawValue)
            return
        }
        lastValidGPSLocation = userLocation

        // 1. Route-constrained map matching (preserves raw GPS in LocationManager; never overwrites raw)
        let elapsed = lastMatchTimestamp.map { userLocation.timestamp.timeIntervalSince($0) }
        let matchResult = activeGeometryIndex?.match(
            location: userLocation,
            previousDistanceAlongRoute: lastMatchTimestamp != nil ? distanceAlongActiveRoute : nil,
            elapsedSeconds: elapsed
        )
        lastMatchTimestamp = userLocation.timestamp

        if let matchResult {
            lastMatchConfidence = matchResult.confidence
            lastCrossTrackDistance = matchResult.crossTrackDistance
            if matchResult.confidence == .high || matchResult.confidence == .medium {
                displayedUserCoordinate = matchResult.matchedCoordinate
                distanceAlongActiveRoute = max(distanceAlongActiveRoute, matchResult.distanceAlongRoute)
            } else {
                displayedUserCoordinate = userLocation.coordinate
            }
            diagnostics.record(
                "MATCH",
                String(
                    format: "conf=%@ xtrack=%.1fm along=%.1fm/%.1fm acc=%.1fm spd=%.1f",
                    matchResult.confidence.rawValue,
                    matchResult.crossTrackDistance,
                    distanceAlongActiveRoute,
                    route.distance,
                    userLocation.horizontalAccuracy,
                    userLocation.speed
                )
            )
        } else {
            lastMatchConfidence = .low
            displayedUserCoordinate = userLocation.coordinate
        }

        // 2. Check arrival at destination (requires both proximity AND near end of actual route)
        let totalLen = max(activeGeometryIndex?.totalLengthMeters ?? route.distance, 1)
        let remAlong = max(0, totalLen - distanceAlongActiveRoute)
        if let dest = destination {
            let destLoc = CLLocation(latitude: dest.coordinate.latitude, longitude: dest.coordinate.longitude)
            let distToDest = userLocation.distance(from: destLoc)
            let nearRouteEnd = remAlong <= 120 || route.distance <= 150
            if distToDest <= Self.arrivalThresholdMeters && nearRouteEnd {
                mode = .arrived
                Self.isAnySessionActive = false
                remainingDistance = 0
                remainingTime = 0
                pendingWatchAlert = nil
                let arrSymbol = NavigationArrowRegistry.resolvedSymbol(for: .arrival, globalStyle: WatchNotificationFormatter.currentArrowStyle)
                let arrLine = arrSymbol.isEmpty ? "Đã đến nơi" : "\(arrSymbol) Đã đến nơi"
                let msg = WatchNotificationFormatter.formatEvent(
                    key: "arrived-\(dest.id)",
                    line1: arrLine,
                    line2: dest.name
                )
                sendWatchAlert(candidate: nil, key: msg.key, title: msg.title, body: msg.body, band: band, model: model)
                return
            }
            if distToDest <= 150 && nearRouteEnd {
                let arrSymbol = NavigationArrowRegistry.resolvedSymbol(for: .arrival, globalStyle: WatchNotificationFormatter.currentArrowStyle)
                let appLine = arrSymbol.isEmpty ? "Sắp đến nơi" : "\(arrSymbol) Sắp đến nơi"
                let msg = WatchNotificationFormatter.formatEvent(
                    key: "approaching-\(dest.id)",
                    line1: WatchNotificationFormatter.formatWatchDistance(distToDest),
                    line2: appLine,
                    line3: dest.name
                )
                sendWatchAlert(candidate: nil, key: msg.key, title: msg.title, body: msg.body, band: band, model: model)
            }
        }

        // 3. Strict sequential maneuver progression (never skips short segments; lookahead is read-only)
        if !stepAnchors.isEmpty {
            let progress = distanceAlongActiveRoute
            let stepEvents = sequenceController.advance(distanceAlongRoute: progress, confidence: lastMatchConfidence)
            for evt in stepEvents {
                if evt.kind == "STEP_ADVANCE" {
                    alertEngine.markManeuverCompleted(stepIndex: evt.stepIndex)
                    if pendingWatchAlert?.candidate?.stepIndex == evt.stepIndex {
                        pendingWatchAlert = nil
                    }
                    diagnostics.record(
                        "STEP_ADVANCE",
                        "completed=\(evt.stepIndex) next=\(sequenceController.activeIndex) along=\(Int(evt.alongRoute))m tol=\(Int(evt.tolerance))m reason=\(evt.reason)"
                    )
                } else if evt.kind == "MISSED_MANEUVER" {
                    alertEngine.markManeuverCompleted(stepIndex: evt.stepIndex)
                    diagnostics.record(
                        "MISSED_MANEUVER",
                        "step=\(evt.stepIndex) along=\(Int(evt.alongRoute))m tol=\(Int(evt.tolerance))m reason=\(evt.reason)"
                    )
                }
            }
            currentStepIndex = sequenceController.activeIndex

            let activeIdx = min(currentStepIndex, stepAnchors.count - 1)
            let activeAnchor = stepAnchors[activeIdx].anchor
            let distToManeuver = max(0, activeAnchor.triggerAlongRoute - progress)
            distanceToNextTurn = distToManeuver

            let lookaheadEnd = min(activeIdx + 3, stepAnchors.count)
            let rev = alertEngine.routeRevisionID
            let lookahead = (activeIdx..<lookaheadEnd).map { idx in
                ManeuverLookaheadItem(
                    stepIndex: idx,
                    routeRevisionID: rev,
                    triggerAlongRoute: stepAnchors[idx].anchor.triggerAlongRoute,
                    rawInstruction: stepAnchors[idx].anchor.rawInstruction
                )
            }

            let eval = alertEngine.evaluateTurn(
                stepIndex: activeIdx,
                rawInstruction: activeAnchor.rawInstruction,
                distanceMeters: distToManeuver,
                speedMetersPerSecond: userLocation.speed,
                lookahead: lookahead
            )
            if let candidate = eval.candidate {
                sendWatchAlert(
                    candidate: candidate,
                    key: candidate.identityKey,
                    title: candidate.message.title,
                    body: candidate.message.body,
                    band: band,
                    model: model
                )
            } else if let suppressed = eval.suppressedReason {
                diagnostics.record("ALERT_SUPPRESSED", "step=\(activeIdx) reason=\(suppressed.rawValue)")
            }
        }

        // 4. Confidence-aware independent off-route detection (skipped while rerouting or stabilizing)
        let inStabilization = rerouteStabilizeUntil.map { Date() < $0 } ?? false
        if reroutingState == .reacquiringPosition,
           (lastMatchConfidence == .high || lastMatchConfidence == .medium) {
            reroutingState = .navigating
            diagnostics.record("REACQUIRED", "rev=\(alertEngine.routeRevisionID) conf=\(lastMatchConfidence.rawValue)")
        }

        let rawCrossTrack = matchResult?.crossTrackDistance ?? Self.minimumSegmentDistance(from: userLocation.coordinate, to: route.polyline)
        let baseLimit: CLLocationDistance = (transportMode == .walking) ? 35 : 50
        let offRouteLimit = max(baseLimit, userLocation.horizontalAccuracy * 1.4)
        let isStationary = userLocation.speed >= 0 && userLocation.speed < 0.6
        let courseDiverged: Bool = {
            guard let segBearing = matchResult?.segmentBearing,
                  userLocation.speed >= 2.0,
                  userLocation.course >= 0,
                  userLocation.courseAccuracy >= 0,
                  userLocation.courseAccuracy <= 45 else { return false }
            return abs(RouteGeometryIndex.shortestAngleDelta(from: userLocation.course, to: segBearing)) > 65
        }()

        if !isRerouting && !inStabilization && rawCrossTrack > offRouteLimit && !(isStationary && rawCrossTrack < offRouteLimit * 1.5) {
            offRouteCount += 1
            if offRouteStartTime == nil { offRouteStartTime = userLocation.timestamp }
            let sustained = userLocation.timestamp.timeIntervalSince(offRouteStartTime ?? userLocation.timestamp)
            diagnostics.record("OFF_ROUTE", "count=\(offRouteCount) dt=\(String(format: "%.1f", sustained))s xtrack=\(Int(rawCrossTrack))m limit=\(Int(offRouteLimit))m courseDiv=\(courseDiverged)")

            let shouldReroute = (offRouteCount >= 3 && sustained >= 4.0) ||
                (courseDiverged && offRouteCount >= 2 && sustained >= 3.0 && rawCrossTrack > offRouteLimit * 1.2)
            if shouldReroute {
                reroutingState = .offRouteConfirmed
                triggerReroute(from: userLocation, band: band, model: model)
            }
        } else if !isRerouting && !inStabilization {
            offRouteCount = 0
            offRouteStartTime = nil
        }

        // 5. Remaining distance & time from route progress
        remainingDistance = remAlong
        remainingTime = route.expectedTravelTime * min(remAlong / totalLen, 1.0)
    }

    func flushPendingWatchAlertIfReady(band: Band?, model: AppModel) {
        guard mode == .activeNavigation || mode == .arrived,
              var pending = pendingWatchAlert,
              !model.link.phase.isBusy else {
            return
        }
        // Revalidate queued alert against current session, route revision, maneuver progress, and retry budget
        if let candidate = pending.candidate {
            guard candidate.sessionID == alertEngine.sessionID,
                  candidate.routeRevisionID == alertEngine.routeRevisionID,
                  candidate.stepIndex >= currentStepIndex,
                  alertEngine.state(for: candidate.stepIndex) != .completed else {
                pendingWatchAlert = nil
                diagnostics.record("ALERT_SUPPRESSED", AlertSuppressionReason.staleRouteRevision.rawValue)
                return
            }
        }
        guard pending.retryCount < Self.maxPendingRetries else {
            pendingWatchAlert = nil
            diagnostics.record("ALERT_SUPPRESSED", AlertSuppressionReason.retryLimitReached.rawValue)
            return
        }
        pending.retryCount += 1
        pendingWatchAlert = nil
        sendWatchAlert(
            candidate: pending.candidate,
            key: pending.key,
            title: pending.title,
            body: pending.body,
            retryCount: pending.retryCount,
            band: band,
            model: model
        )
    }

    func handleLinkPhaseChange(_ phase: BandLink.Phase) {
        guard hasActiveDispatch else { return }
        switch phase {
        case .done:
            hasActiveDispatch = false
            watchNotificationStatus = "Đã gửi đến đồng hồ"
            diagnostics.record("DISPATCH_COMPLETED", "ble_session=done")
        case .failed(let message):
            hasActiveDispatch = false
            watchNotificationStatus = "Gửi đồng hồ thất bại"
            diagnostics.record("DISPATCH_FAILED", "reason=\(message)")
        case .partial(let reason):
            hasActiveDispatch = false
            diagnostics.record("DISPATCH_PARTIAL", "reason=\(reason)")
        default:
            break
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
        rerouteDirections?.cancel()
        rerouteDirections = nil
        routeRequestGeneration += 1
        activeRoute = nil
        activeGeometryIndex = nil
        stepAnchors = []
        sequenceController.configure(anchors: [])
        displayedUserCoordinate = nil
        lastMatchConfidence = .low
        lastCrossTrackDistance = 0
        distanceAlongActiveRoute = 0
        lastMatchTimestamp = nil
        pendingWatchAlert = nil
        routeOptions = []
        currentStepIndex = 0
        distanceToNextTurn = 0
        remainingDistance = 0
        remainingTime = 0
        isRerouting = false
        reroutingState = .navigating
        offRouteCount = 0
        offRouteStartTime = nil
        rerouteStabilizeUntil = nil
        emittedOffRouteEpisodes.removeAll()
        lastValidGPSLocation = nil
        lastAlertKey = nil
        hasActiveDispatch = false
        watchNotificationStatus = nil
        alertEngine.reset()
        Self.isAnySessionActive = false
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
        alertEngine.startNewSession()
        rerouteEpisodeID = 0
        emittedOffRouteEpisodes.removeAll()
        rerouteStabilizeUntil = nil
        reroutingState = .navigating
        configureActiveRoute(route, reacquireFrom: nil)
        isRerouting = false
        lastAlertKey = nil
        pendingWatchAlert = nil
        Self.isAnySessionActive = true
        mode = .activeNavigation

        let startSymbol = NavigationArrowRegistry.resolvedSymbol(for: .navigationStarted, globalStyle: WatchNotificationFormatter.currentArrowStyle)
        let startLine1 = startSymbol.isEmpty ? "Bắt đầu điều hướng" : "\(startSymbol) Bắt đầu điều hướng"
        let startMsg = WatchNotificationFormatter.formatEvent(
            key: "start-\(alertEngine.sessionID.uuidString)",
            line1: startLine1,
            line2: Self.formatDuration(route.expectedTravelTime),
            line3: destination?.name ?? "Điểm đến"
        )
        sendWatchAlert(candidate: nil, key: startMsg.key, title: startMsg.title, body: startMsg.body, band: band, model: model)
    }

    private func configureActiveRoute(_ route: MKRoute, reacquireFrom latestGPS: CLLocation?) {
        activeRoute = route
        let index = RouteGeometryIndex(polyline: route.polyline)
        activeGeometryIndex = index
        distanceAlongActiveRoute = 0
        lastMatchTimestamp = nil
        lastCrossTrackDistance = 0
        lastMatchConfidence = .low
        displayedUserCoordinate = nil
        offRouteCount = 0
        offRouteStartTime = nil
        remainingDistance = route.distance
        remainingTime = route.expectedTravelTime

        let steps = route.steps.filter { !$0.instructions.isEmpty }
        var anchors: [StepAnchor] = []
        anchors.reserveCapacity(steps.count)
        var prevEnd: CLLocationDistance = 0

        for (i, step) in steps.enumerated() {
            let startCoord = step.polyline.pointCount > 0 ? step.polyline.points()[0].coordinate : CLLocationCoordinate2D()
            let endCoord = Self.coordinate(atEndOf: step.polyline)
            let startAlong = CLLocationCoordinate2DIsValid(startCoord)
                ? (index.match(location: CLLocation(latitude: startCoord.latitude, longitude: startCoord.longitude), previousDistanceAlongRoute: prevEnd, elapsedSeconds: nil)?.distanceAlongRoute ?? prevEnd)
                : prevEnd
            let endAlong = CLLocationCoordinate2DIsValid(endCoord)
                ? (index.match(location: CLLocation(latitude: endCoord.latitude, longitude: endCoord.longitude), previousDistanceAlongRoute: startAlong, elapsedSeconds: nil)?.distanceAlongRoute ?? (startAlong + step.distance))
                : (startAlong + step.distance)
            // Avoid i==0 and i==1 colliding at the same endAlong[0] == startAlong[1] intersection
            let triggerAlong = (i == 0 && steps.count == 1) ? max(endAlong, startAlong) : startAlong
            let modelAnchor = ActionableManeuverAnchor(
                stepIndex: i,
                startAlongRoute: startAlong,
                endAlongRoute: max(endAlong, startAlong),
                triggerAlongRoute: triggerAlong,
                rawInstruction: step.instructions
            )
            anchors.append(StepAnchor(step: step, anchor: modelAnchor))
            diagnostics.record(
                "ROUTE_STEP",
                "idx=\(i) start=\(Int(startAlong))m end=\(Int(endAlong))m trig=\(Int(triggerAlong))m stepDist=\(Int(step.distance))m instr=\(step.instructions)"
            )
            prevEnd = max(endAlong, startAlong)
        }
        stepAnchors = anchors
        sequenceController.configure(anchors: anchors.map(\.anchor))
        currentStepIndex = sequenceController.activeIndex

        // Post-reroute position reacquisition on the newly committed route
        if let gps = latestGPS, let match = index.match(location: gps, previousDistanceAlongRoute: nil, elapsedSeconds: nil) {
            lastMatchTimestamp = gps.timestamp
            lastMatchConfidence = match.confidence
            lastCrossTrackDistance = match.crossTrackDistance
            if match.confidence == .high || match.confidence == .medium {
                displayedUserCoordinate = match.matchedCoordinate
                distanceAlongActiveRoute = match.distanceAlongRoute
                reroutingState = .navigating
                let reacquiredEvents = sequenceController.advance(distanceAlongRoute: match.distanceAlongRoute, confidence: match.confidence)
                for evt in reacquiredEvents {
                    alertEngine.markManeuverCompleted(stepIndex: evt.stepIndex)
                    diagnostics.record(evt.kind, "reacquire step=\(evt.stepIndex) along=\(Int(evt.alongRoute))m reason=\(evt.reason)")
                }
                currentStepIndex = sequenceController.activeIndex
            } else {
                displayedUserCoordinate = gps.coordinate
                reroutingState = .reacquiringPosition
            }
            let totalLen = max(index.totalLengthMeters, 1)
            let remAlong = max(0, totalLen - distanceAlongActiveRoute)
            remainingDistance = remAlong
            remainingTime = route.expectedTravelTime * min(remAlong / totalLen, 1.0)
        }

        if anchors.indices.contains(currentStepIndex) {
            distanceToNextTurn = max(0, anchors[currentStepIndex].anchor.triggerAlongRoute - distanceAlongActiveRoute)
        } else {
            distanceToNextTurn = route.distance
        }
    }

    private static func isDepartureStep(_ instruction: String) -> Bool {
        let lower = instruction.lowercased()
        return lower.contains("proceed") || lower.contains("head ") || lower.contains("về hướng") || lower.contains("xuất phát")
    }

    private func triggerReroute(from userLocation: CLLocation, band: Band?, model: AppModel) {
        guard mode == .activeNavigation, !isRerouting, let dest = destination else { return }
        let originLoc = lastValidGPSLocation ?? userLocation
        guard CLLocationCoordinate2DIsValid(originLoc.coordinate) else { return }

        rerouteTask?.cancel()
        rerouteDirections?.cancel()
        rerouteEpisodeID += 1
        let episode = rerouteEpisodeID
        isRerouting = true
        reroutingState = .rerouting
        pendingWatchAlert = nil

        diagnostics.record(
            "REROUTE_START",
            "ep=\(episode) origin=\(String(format: "%.5f,%.5f", originLoc.coordinate.latitude, originLoc.coordinate.longitude)) acc=\(Int(originLoc.horizontalAccuracy))m"
        )

        if !emittedOffRouteEpisodes.contains(episode) {
            emittedOffRouteEpisodes.insert(episode)
            sendWatchAlert(
                candidate: nil,
                key: "offroute-ep-\(episode)",
                title: "Đi sai đường",
                body: "🔄 Đang tính lại tuyến đường...",
                band: band,
                model: model
            )
        }

        let request = makeRequest(origin: originLoc.coordinate, destination: dest.coordinate, mode: transportMode, alternates: false)
        let directions = MKDirections(request: request)
        rerouteDirections = directions

        rerouteTask = Task { [weak self] in
            guard let self else { return }
            do {
                let response = try await directions.calculate()
                guard !Task.isCancelled,
                      self.mode == .activeNavigation,
                      episode == self.rerouteEpisodeID else {
                    return
                }
                self.isRerouting = false
                self.rerouteDirections = nil
                if let newRoute = response.routes.first {
                    let oldRev = self.alertEngine.routeRevisionID
                    self.alertEngine.resetForReroute()
                    self.pendingWatchAlert = nil
                    self.reroutingState = .routeCommitted
                    self.rerouteStabilizeUntil = Date().addingTimeInterval(3.5)
                    let commitGPS = self.lastValidGPSLocation ?? originLoc
                    self.configureActiveRoute(newRoute, reacquireFrom: commitGPS)
                    self.diagnostics.record(
                        "REROUTE_COMMIT",
                        "ep=\(episode) oldRev=\(oldRev) newRev=\(self.alertEngine.routeRevisionID) state=\(self.reroutingState.rawValue) step=\(self.currentStepIndex)"
                    )
                    let rerouteMsg = WatchNotificationFormatter.formatEvent(
                        key: "rerouted-ep-\(episode)-rev-\(self.alertEngine.routeRevisionID)",
                        line1: Self.formatDuration(newRoute.expectedTravelTime),
                        line2: "🔄 Lộ trình mới",
                        line3: Self.formatDistance(newRoute.distance)
                    )
                    self.sendWatchAlert(candidate: nil, key: rerouteMsg.key, title: rerouteMsg.title, body: rerouteMsg.body, band: band, model: model)
                } else {
                    self.reroutingState = .navigating
                    self.offRouteCount = 0
                    self.offRouteStartTime = nil
                }
            } catch {
                guard !Task.isCancelled, episode == self.rerouteEpisodeID else { return }
                self.isRerouting = false
                self.rerouteDirections = nil
                self.reroutingState = .navigating
                self.offRouteCount = 0
                self.offRouteStartTime = nil
                self.diagnostics.record("REROUTE_FAILED", "ep=\(episode) err=\(error.localizedDescription)")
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

    private func sendWatchAlert(
        candidate: WatchAlertCandidate?,
        key: String,
        title: String,
        body: String,
        retryCount: Int = 0,
        band: Band?,
        model: AppModel
    ) {
        guard mode == .activeNavigation || mode == .arrived else {
            diagnostics.record("ALERT_SUPPRESSED", AlertSuppressionReason.previewMode.rawValue)
            return
        }
        guard key != lastAlertKey else {
            diagnostics.record("ALERT_SUPPRESSED", AlertSuppressionReason.duplicateAlert.rawValue)
            return
        }

        guard let band else {
            watchNotificationStatus = "Chưa kết nối đồng hồ"
            diagnostics.record("ALERT_SUPPRESSED", AlertSuppressionReason.bluetoothDisconnected.rawValue)
            return
        }
        guard !model.link.phase.isBusy else {
            if retryCount < Self.maxPendingRetries {
                if let existing = pendingWatchAlert {
                    if existing.shouldBeReplaced(by: candidate) {
                        pendingWatchAlert = ChronologicalPendingAlert(candidate: candidate, key: key, title: title, body: body, retryCount: retryCount)
                        watchNotificationStatus = "Đang chờ đồng hồ rảnh..."
                        diagnostics.record("QUEUE_REPLACE", "key=\(key) step=\(candidate?.stepIndex ?? -1) retry=\(retryCount)")
                    } else {
                        diagnostics.record("ALERT_SUPPRESSED", "FUTURE_STEP_BLOCKED key=\(key) activeStep=\(existing.candidate?.stepIndex ?? -1)")
                    }
                } else {
                    pendingWatchAlert = ChronologicalPendingAlert(candidate: candidate, key: key, title: title, body: body, retryCount: retryCount)
                    watchNotificationStatus = "Đang chờ đồng hồ rảnh..."
                    diagnostics.record("ALERT_QUEUED", "\(AlertSuppressionReason.bleBusy.rawValue) key=\(key) retry=\(retryCount)")
                }
            } else {
                diagnostics.record("ALERT_SUPPRESSED", AlertSuppressionReason.retryLimitReached.rawValue)
            }
            return
        }

        lastAlertKey = key
        if let candidate {
            alertEngine.confirmDispatched(candidate)
        }
        hasActiveDispatch = true
        model.notify(band, title: title, body: body)
        watchNotificationStatus = "Đang gửi đến \(band.shortName)"
        diagnostics.record("DISPATCH_STARTED", "key=\(key) title=\(title)")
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

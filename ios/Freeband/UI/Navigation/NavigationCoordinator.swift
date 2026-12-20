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

    @Published private(set) var routeOptions: [MKRoute] = []
    @Published var selectedRouteIndex: Int = 0
    @Published private(set) var isLoadingRoutes = false
    @Published var routeError: String?
    @Published private(set) var modeETAs: [PlaceTransportMode: String] = [:]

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

    var selectedRoute: MKRoute? {
        guard routeOptions.indices.contains(selectedRouteIndex) else { return routeOptions.first }
        return routeOptions[selectedRouteIndex]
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
        selectedRouteIndex = 0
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

    func selectRoute(at index: Int) {
        guard routeOptions.indices.contains(index) else { return }
        selectedRouteIndex = index
    }

    func calculateRoutes(userLocation: CLLocation?) {
        routeTask?.cancel()
        guard let dest = destination else { return }
        guard let originCoord = customOrigin?.coordinate ?? userLocation?.coordinate else {
            routeOptions = []
            routeError = "Cần vị trí GPS hợp lệ để tính tuyến đường."
            isLoadingRoutes = false
            return
        }

        let currentMode = transportMode
        let request = makeRequest(origin: originCoord, destination: dest.coordinate, mode: currentMode, alternates: true)

        isLoadingRoutes = true
        routeError = nil

        routeTask = Task { [weak self] in
            guard let self else { return }
            do {
                let response = try await MKDirections(request: request).calculate()
                guard !Task.isCancelled else { return }
                self.isLoadingRoutes = false
                let sorted = response.routes.sorted { $0.expectedTravelTime < $1.expectedTravelTime }
                self.routeOptions = sorted
                self.selectedRouteIndex = 0
                if let fastest = sorted.first {
                    self.modeETAs[currentMode] = Self.formatDuration(fastest.expectedTravelTime)
                } else {
                    self.routeError = "Không tìm thấy tuyến đường khả dụng."
                }
            } catch {
                guard !Task.isCancelled else { return }
                self.isLoadingRoutes = false
                self.routeOptions = []
                self.routeError = "Không thể tính tuyến đường cho phương tiện này."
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
                self.routeOptions = [route]
                self.selectedRouteIndex = 0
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
                sendWatchAlert(
                    key: "arrived-\(dest.id)",
                    title: "Đã đến nơi",
                    body: dest.name,
                    band: band,
                    model: model
                )
                return
            }
            if distToDest <= 150 {
                sendWatchAlert(
                    key: "approaching-\(dest.id)",
                    title: "Sắp đến nơi",
                    body: "\(dest.name) · \(Self.formatDistance(distToDest))",
                    band: band,
                    model: model
                )
            }
        }

        // Advance maneuvers along steps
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

            let active = steps[min(currentStepIndex, steps.count - 1)]
            if distToStepEnd <= 120 && distToStepEnd > 40 {
                sendWatchAlert(
                    key: "prepare-\(currentStepIndex)",
                    title: "Chuẩn bị rẽ",
                    body: "\(Self.formatDistance(distToStepEnd)) · \(active.instructions)",
                    band: band,
                    model: model
                )
            } else if distToStepEnd <= 40 {
                sendWatchAlert(
                    key: "turn-\(currentStepIndex)",
                    title: "Sắp đến điểm rẽ",
                    body: active.instructions,
                    band: band,
                    model: model
                )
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
        isLoadingRoutes = false
        routeOptions = []
        selectedRouteIndex = 0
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
        mode = .activeNavigation

        let title = "Bắt đầu hành trình"
        let body = "\(destination?.name ?? "Điểm đến") · \(Self.formatDuration(route.expectedTravelTime))"
        sendWatchAlert(key: "start-\(route.distance)", title: title, body: body, band: band, model: model)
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
                    self.sendWatchAlert(
                        key: "rerouted-\(Int(Date().timeIntervalSince1970 / 20))",
                        title: "Đã cập nhật lộ trình",
                        body: "\(Self.formatDuration(newRoute.expectedTravelTime)) · \(Self.formatDistance(newRoute.distance))",
                        band: band,
                        model: model
                    )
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

    static func midpoint(of polyline: MKPolyline) -> CLLocationCoordinate2D {
        let count = polyline.pointCount
        guard count > 0 else { return CLLocationCoordinate2D() }
        let mid = polyline.points()[count / 2]
        return mid.coordinate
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
}

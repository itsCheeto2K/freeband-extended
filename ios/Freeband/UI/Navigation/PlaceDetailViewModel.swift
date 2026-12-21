import CoreLocation
import MapKit
import SwiftUI

/// Manages state, async cancellation, Look Around loading, and `MKDirections` route preview
/// for the currently selected place.
@MainActor
final class PlaceDetailViewModel: ObservableObject {
    @Published var selectedPlace: MapPlaceResult?
    @Published private(set) var selectedMapItem: MKMapItem?
    @Published private(set) var placeDetails: PlaceDetails?
    @Published private(set) var isLoadingPlaceDetails = false
    @Published private(set) var placeDetailsError: String?
    @Published var sheetDetent: PlaceSheetDetent = .medium
    @Published private(set) var lookAroundScene: MKLookAroundScene?
    @Published private(set) var routePreview: PlaceRoutePreview?
    @Published var isShowingRoutePreview = false
    @Published var selectedTransportMode: PlaceTransportMode = .automobile
    @Published private(set) var isLoadingRoute = false
    @Published private(set) var routeError: String?

    private let service = PlaceDetailService()
    private var detailsTask: Task<Void, Never>?
    private var routeTask: Task<Void, Never>?

    var isPresented: Bool { selectedPlace != nil }

    func select(mapFeature: MapFeature, userLocation: CLLocation?) {
        cancelAll()
        let fallbackCoord = mapFeature.coordinate
        let title = mapFeature.title ?? "Địa điểm"
        let placeholder = MapPlaceResult(
            stored: StoredPlace(
                id: "feature-\(String(format: "%.5f", fallbackCoord.latitude))-\(String(format: "%.5f", fallbackCoord.longitude))",
                name: title,
                subtitle: "",
                latitude: fallbackCoord.latitude,
                longitude: fallbackCoord.longitude
            )
        )
        selectedPlace = placeholder
        selectedMapItem = nil
        placeDetails = PlaceDetails(
            id: placeholder.id,
            name: title,
            address: "",
            categoryTitle: mapFeature.pointOfInterestCategory?.freebandVietnameseName,
            coordinate: fallbackCoord,
            phoneNumber: nil,
            websiteURL: nil,
            timeZoneIdentifier: nil,
            mapItem: nil
        )
        sheetDetent = .medium
        isShowingRoutePreview = false
        routePreview = nil
        routeError = nil
        lookAroundScene = nil
        placeDetailsError = nil
        isLoadingPlaceDetails = true

        let targetID = placeholder.id
        detailsTask = Task { [weak self] in
            guard let self else { return }
            do {
                let item = try await service.fetchMapItem(for: mapFeature)
                guard !Task.isCancelled, self.selectedPlace?.id == targetID else { return }
                let updatedPlace = MapPlaceResult(mapItem: item)
                self.selectedMapItem = item
                self.placeDetails = Self.makeDetails(id: targetID, mapItem: item)
                self.selectedPlace = updatedPlace
                self.isLoadingPlaceDetails = false

                let scene = await service.fetchLookAroundScene(for: item)
                guard !Task.isCancelled, self.selectedPlace?.id == updatedPlace.id else { return }
                self.lookAroundScene = scene
            } catch {
                guard !Task.isCancelled, self.selectedPlace?.id == targetID else { return }
                self.isLoadingPlaceDetails = false
                self.placeDetailsError = "Không thể tải đầy đủ thông tin từ Apple Maps."
                let scene = await service.fetchLookAroundScene(coordinate: fallbackCoord)
                guard !Task.isCancelled, self.selectedPlace?.id == targetID else { return }
                self.lookAroundScene = scene
            }
        }
    }

    func select(place: MapPlaceResult, mapItem: MKMapItem? = nil) {
        cancelAll()
        selectedPlace = place
        selectedMapItem = mapItem
        sheetDetent = .medium
        isShowingRoutePreview = false
        routePreview = nil
        routeError = nil
        lookAroundScene = nil
        placeDetailsError = nil

        if let mapItem {
            placeDetails = Self.makeDetails(id: place.id, mapItem: mapItem, sourceLabel: place.sourceLabel)
            isLoadingPlaceDetails = false
        } else {
            placeDetails = PlaceDetails(
                id: place.id,
                name: place.name,
                address: place.subtitle,
                categoryTitle: place.category.map { $0.title },
                coordinate: place.coordinate,
                phoneNumber: nil,
                websiteURL: nil,
                timeZoneIdentifier: nil,
                sourceLabel: place.sourceLabel,
                mapItem: nil
            )
            // Keep Custom POIs from Google Maps immediately usable even if Apple Maps has no match
            isLoadingPlaceDetails = (place.sourceLabel == nil)
        }

        let targetID = place.id
        detailsTask = Task { [weak self] in
            guard let self else { return }
            let resolvedItem: MKMapItem?
            if let mapItem {
                resolvedItem = mapItem
            } else {
                resolvedItem = await service.fetchMapItem(near: place.coordinate, name: place.name)
            }
            guard !Task.isCancelled, self.selectedPlace?.id == targetID else { return }

            if let resolvedItem {
                self.selectedMapItem = resolvedItem
                // Preserve imported Google Maps name & sourceLabel on Custom POIs
                if place.sourceLabel != nil {
                    self.placeDetails = PlaceDetails(
                        id: targetID,
                        name: place.name,
                        address: resolvedItem.placemark.title ?? place.subtitle,
                        categoryTitle: resolvedItem.pointOfInterestCategory?.freebandVietnameseName,
                        coordinate: place.coordinate,
                        phoneNumber: resolvedItem.phoneNumber?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty,
                        websiteURL: resolvedItem.url,
                        timeZoneIdentifier: resolvedItem.timeZone?.identifier,
                        sourceLabel: place.sourceLabel,
                        mapItem: resolvedItem
                    )
                } else {
                    self.placeDetails = Self.makeDetails(id: targetID, mapItem: resolvedItem)
                }
            }
            self.isLoadingPlaceDetails = false

            let scene: MKLookAroundScene?
            if let resolvedItem {
                scene = await service.fetchLookAroundScene(for: resolvedItem)
            } else {
                scene = await service.fetchLookAroundScene(coordinate: place.coordinate)
            }
            guard !Task.isCancelled, self.selectedPlace?.id == targetID else { return }
            self.lookAroundScene = scene
        }
    }

    func openRoutePreview(from userLocation: CLLocation?, mode: PlaceTransportMode? = nil) {
        isShowingRoutePreview = true
        if let mode {
            selectedTransportMode = mode
        }
        loadRoute(from: userLocation)
    }

    func loadRoute(from userLocation: CLLocation?) {
        routeTask?.cancel()
        guard let origin = userLocation?.coordinate, let destination = selectedPlace?.coordinate else {
            routePreview = nil
            routeError = "Cần vị trí GPS hiện tại để tính tuyến đường."
            isLoadingRoute = false
            return
        }
        let targetID = selectedPlace?.id
        let mode = selectedTransportMode
        isLoadingRoute = true
        routeError = nil

        routeTask = Task { [weak self] in
            guard let self else { return }
            do {
                let preview = try await service.fetchRoute(from: origin, to: destination, mode: mode)
                guard !Task.isCancelled, self.selectedPlace?.id == targetID else { return }
                self.isLoadingRoute = false
                self.routePreview = preview
                if preview == nil {
                    self.routeError = "Không tìm thấy tuyến đường phù hợp."
                }
            } catch {
                guard !Task.isCancelled, self.selectedPlace?.id == targetID else { return }
                self.isLoadingRoute = false
                self.routePreview = nil
                self.routeError = "Không thể tính tuyến đường cho phương tiện này."
            }
        }
    }

    func clear() {
        cancelAll()
        selectedPlace = nil
        selectedMapItem = nil
        placeDetails = nil
        lookAroundScene = nil
        routePreview = nil
        isShowingRoutePreview = false
        isLoadingPlaceDetails = false
        isLoadingRoute = false
        placeDetailsError = nil
        routeError = nil
        sheetDetent = .medium
    }

    private func cancelAll() {
        detailsTask?.cancel()
        detailsTask = nil
        routeTask?.cancel()
        routeTask = nil
    }

    private static func makeDetails(id: String, mapItem: MKMapItem, sourceLabel: String? = nil) -> PlaceDetails {
        PlaceDetails(
            id: id,
            name: mapItem.name ?? mapItem.placemark.title ?? "Địa điểm",
            address: mapItem.placemark.title ?? "",
            categoryTitle: mapItem.pointOfInterestCategory?.freebandVietnameseName,
            coordinate: mapItem.placemark.coordinate,
            phoneNumber: mapItem.phoneNumber?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty,
            websiteURL: mapItem.url,
            timeZoneIdentifier: mapItem.timeZone?.identifier,
            sourceLabel: sourceLabel,
            mapItem: mapItem
        )
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}

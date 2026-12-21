import CoreLocation
import MapKit
import SwiftUI

/// Fetches real Apple MapKit data for selected POIs: `MKMapItem`, `MKLookAroundScene`, and `MKDirections`.
final class PlaceDetailService {
    func fetchMapItem(for feature: MapFeature) async throws -> MKMapItem {
        let request = MKMapItemRequest(feature: feature)
        return try await request.mapItem
    }

    func fetchMapItem(near coordinate: CLLocationCoordinate2D, name: String) async -> MKMapItem? {
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = name
        request.region = MKCoordinateRegion(
            center: coordinate,
            span: MKCoordinateSpan(latitudeDelta: 0.01, longitudeDelta: 0.01)
        )
        do {
            let response = try await MKLocalSearch(request: request).start()
            let target = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
            return response.mapItems
                .filter {
                    let loc = CLLocation(
                        latitude: $0.placemark.coordinate.latitude,
                        longitude: $0.placemark.coordinate.longitude
                    )
                    return loc.distance(from: target) <= 250
                }
                .first
        } catch {
            return nil
        }
    }

    func fetchLookAroundScene(for mapItem: MKMapItem) async -> MKLookAroundScene? {
        let request = MKLookAroundSceneRequest(mapItem: mapItem)
        return try? await request.scene
    }

    func fetchLookAroundScene(coordinate: CLLocationCoordinate2D) async -> MKLookAroundScene? {
        let request = MKLookAroundSceneRequest(coordinate: coordinate)
        return try? await request.scene
    }

    func fetchRoute(
        from origin: CLLocationCoordinate2D,
        to destination: CLLocationCoordinate2D,
        mode: PlaceTransportMode
    ) async throws -> PlaceRoutePreview? {
        guard let mkType = mode.mkType else { return nil }
        let request = MKDirections.Request()
        request.source = MKMapItem(placemark: MKPlacemark(coordinate: origin))
        request.destination = MKMapItem(placemark: MKPlacemark(coordinate: destination))
        request.transportType = mkType
        request.requestsAlternateRoutes = false

        let response = try await MKDirections(request: request).calculate()
        guard let route = response.routes.first else { return nil }
        return PlaceRoutePreview(
            transportMode: mode,
            route: route,
            distanceMeters: route.distance,
            expectedTravelTime: route.expectedTravelTime
        )
    }
}

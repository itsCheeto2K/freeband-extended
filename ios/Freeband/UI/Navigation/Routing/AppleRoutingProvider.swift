import CoreLocation
import Foundation
import MapKit

/// Apple MapKit routing provider backing `.automobile`, `.walking`, and `.transit`.
final class AppleRoutingProvider: RoutingProvider {
    let providerID = "apple_mapkit"
    let capabilities = RoutingCapabilities(
        supportsAlternateRoutes: true,
        supportsAvoidTolls: true,
        supportsAvoidHighways: true,
        supportsMotorcycle: false,
        supportsLiveTraffic: false
    )

    func calculateRoutes(
        from origin: CLLocationCoordinate2D,
        to destination: CLLocationCoordinate2D,
        mode: PlaceTransportMode,
        avoidTolls: Bool,
        avoidHighways: Bool,
        alternates: Bool
    ) async throws -> [NormalizedRoute] {
        guard let mkType = mode.mkType else {
            throw RoutingError.unsupportedMode
        }

        let request = MKDirections.Request()
        request.source = MKMapItem(placemark: MKPlacemark(coordinate: origin))
        request.destination = MKMapItem(placemark: MKPlacemark(coordinate: destination))
        request.transportType = mkType
        request.requestsAlternateRoutes = alternates
        if mode == .automobile {
            request.tollPreference = avoidTolls ? .avoid : .any
            request.highwayPreference = avoidHighways ? .avoid : .any
        }

        let response = try await MKDirections(request: request).calculate()
        let sorted = response.routes.sorted { $0.expectedTravelTime < $1.expectedTravelTime }

        return sorted.map { route in
            let filteredSteps = route.steps.filter { !$0.instructions.isEmpty }
            let maneuvers: [NormalizedManeuver] = filteredSteps.enumerated().map { idx, step in
                let count = step.polyline.pointCount
                let endCoord = count > 0 ? step.polyline.points()[count - 1].coordinate : destination
                return NormalizedManeuver(
                    id: idx,
                    typeCode: 0,
                    instruction: step.instructions,
                    streetNames: [],
                    beginShapeIndex: 0,
                    endShapeIndex: max(count - 1, 0),
                    distanceMeters: step.distance,
                    endCoordinate: endCoord
                )
            }

            let leg = NormalizedRouteLeg(
                distanceMeters: route.distance,
                durationSeconds: route.expectedTravelTime,
                maneuvers: maneuvers
            )
            let id = NormalizedRoute.makeStableID(
                providerID: providerID,
                distance: route.distance,
                duration: route.expectedTravelTime,
                polyline: route.polyline
            )

            return NormalizedRoute(
                id: id,
                providerID: providerID,
                transportMode: mode,
                polyline: route.polyline,
                distanceMeters: route.distance,
                expectedTravelTime: route.expectedTravelTime,
                summaryName: route.name,
                legs: [leg],
                dataProvenance: "Apple MapKit",
                sampledPoints: NormalizedRoute.samplePoints(from: route.polyline)
            )
        }
    }
}

import CoreLocation
import Foundation
import MapKit

/// Self-hosted OpenStreetMap + Valhalla routing provider for true motorcycle/motor_scooter routing.
/// - Decodes Valhalla `polyline6` (precision 1e6 — never 1e5).
/// - Uses structured numeric `maneuver.type` + raw OSM `street_names` via `VietnameseManeuverFormatter`.
/// - Never silently falls back to Apple `.automobile` routing when unavailable.
final class ValhallaRoutingProvider: RoutingProvider {
    let providerID = "valhalla"
    let capabilities = RoutingCapabilities(
        supportsAlternateRoutes: true,
        supportsAvoidTolls: true,
        supportsAvoidHighways: true,
        supportsMotorcycle: true,
        supportsLiveTraffic: false
    )

    static let serverURLKey = "freeband.valhalla.serverURL"
    static let profileKey = "freeband.valhalla.profile"

    var serverURLString: String {
        UserDefaults.standard.string(forKey: Self.serverURLKey)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    var profile: ValhallaCostingProfile {
        let raw = UserDefaults.standard.string(forKey: Self.profileKey) ?? ValhallaCostingProfile.motorcycle.rawValue
        return ValhallaCostingProfile(rawValue: raw) ?? .motorcycle
    }

    func calculateRoutes(
        from origin: CLLocationCoordinate2D,
        to destination: CLLocationCoordinate2D,
        mode: PlaceTransportMode,
        avoidTolls: Bool,
        avoidHighways: Bool,
        alternates: Bool
    ) async throws -> [NormalizedRoute] {
        guard mode == .motorcycle else {
            throw RoutingError.unsupportedMode
        }

        let trimmedURL = serverURLString
        guard !trimmedURL.isEmpty,
              let baseURL = URL(string: trimmedURL),
              let scheme = baseURL.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            throw RoutingError.serverNotConfigured
        }

        let routeURL = baseURL.appendingPathComponent("route")
        let costing = profile.rawValue
        let costingOptions: [String: Any]
        if profile == .motorScooter {
            costingOptions = [
                costing: [
                    "top_speed": 60,
                    "use_highways": avoidHighways ? 0.0 : 0.2,
                    "use_tolls": avoidTolls ? 0.0 : 0.5,
                    "use_trails": 0.0
                ]
            ]
        } else {
            costingOptions = [
                costing: [
                    "use_highways": avoidHighways ? 0.0 : 0.2,
                    "use_tolls": avoidTolls ? 0.0 : 0.5,
                    "use_trails": 0.0
                ]
            ]
        }

        let body: [String: Any] = [
            "locations": [
                ["lat": origin.latitude, "lon": origin.longitude],
                ["lat": destination.latitude, "lon": destination.longitude]
            ],
            "costing": costing,
            "costing_options": costingOptions,
            "units": "kilometers",
            "alternates": alternates ? 1 : 0
        ]

        var request = URLRequest(url: routeURL)
        request.httpMethod = "POST"
        request.timeoutInterval = 12
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            throw RoutingError.providerUnavailable(error.localizedDescription)
        }

        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw RoutingError.providerUnavailable("HTTP \((response as? HTTPURLResponse)?.statusCode ?? -1)")
        }

        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let mainTrip = json["trip"] as? [String: Any] else {
            throw RoutingError.invalidResponse
        }

        var routes: [NormalizedRoute] = []
        if let mainRoute = parseTrip(mainTrip, mode: mode, costing: costing) {
            routes.append(mainRoute)
        }
        if let alts = json["alternates"] as? [[String: Any]] {
            for alt in alts {
                if let altTrip = alt["trip"] as? [String: Any],
                   let altRoute = parseTrip(altTrip, mode: mode, costing: costing) {
                    routes.append(altRoute)
                }
            }
        }

        guard !routes.isEmpty else {
            throw RoutingError.noRouteFound
        }
        return routes.sorted { $0.expectedTravelTime < $1.expectedTravelTime }
    }

    private func parseTrip(_ trip: [String: Any], mode: PlaceTransportMode, costing: String) -> NormalizedRoute? {
        guard let legsJSON = trip["legs"] as? [[String: Any]],
              let firstLeg = legsJSON.first,
              let shapeEncoded = firstLeg["shape"] as? String else {
            return nil
        }

        let coordinates = Self.decodePolyline6(shapeEncoded)
        guard !coordinates.isEmpty else { return nil }
        let polyline = MKPolyline(coordinates: coordinates, count: coordinates.count)

        let summary = trip["summary"] as? [String: Any]
        let lengthKM = (summary?["length"] as? Double) ?? ((firstLeg["summary"] as? [String: Any])?["length"] as? Double) ?? 0
        let durationSec = (summary?["time"] as? Double) ?? ((firstLeg["summary"] as? [String: Any])?["time"] as? Double) ?? 0
        let distanceMeters = lengthKM * 1000.0

        let rawManeuvers = (firstLeg["maneuvers"] as? [[String: Any]]) ?? []
        let maneuvers: [NormalizedManeuver] = rawManeuvers.enumerated().map { idx, m in
            let typeCode = m["type"] as? Int ?? 0
            let streets = m["street_names"] as? [String] ?? []
            let beginIdx = min(max(m["begin_shape_index"] as? Int ?? 0, 0), coordinates.count - 1)
            let endIdx = min(max(m["end_shape_index"] as? Int ?? beginIdx, 0), coordinates.count - 1)
            let stepLengthMeters = ((m["length"] as? Double) ?? 0) * 1000.0
            let instruction = VietnameseManeuverFormatter.format(typeCode: typeCode, streetNames: streets)
            return NormalizedManeuver(
                id: idx,
                typeCode: typeCode,
                instruction: instruction,
                streetNames: streets,
                beginShapeIndex: beginIdx,
                endShapeIndex: endIdx,
                distanceMeters: stepLengthMeters,
                endCoordinate: coordinates[endIdx]
            )
        }

        let summaryStreet = maneuvers.first(where: { !$0.streetNames.isEmpty })?.streetNames.first ?? "OSM (\(costing))"
        let leg = NormalizedRouteLeg(
            distanceMeters: distanceMeters,
            durationSeconds: durationSec,
            maneuvers: maneuvers
        )
        let id = NormalizedRoute.makeStableID(
            providerID: providerID,
            distance: distanceMeters,
            duration: durationSec,
            polyline: polyline
        )

        return NormalizedRoute(
            id: id,
            providerID: providerID,
            transportMode: mode,
            polyline: polyline,
            distanceMeters: distanceMeters,
            expectedTravelTime: durationSec,
            summaryName: summaryStreet,
            legs: [leg],
            dataProvenance: "OpenStreetMap · Valhalla (\(costing))",
            sampledPoints: NormalizedRoute.samplePoints(from: polyline)
        )
    }

    /// Official Valhalla encoded polyline6 decoder (precision = `1e6`).
    static func decodePolyline6(_ encoded: String) -> [CLLocationCoordinate2D] {
        var coordinates: [CLLocationCoordinate2D] = []
        let bytes = Array(encoded.utf8)
        var index = 0
        var lat = 0
        var lon = 0
        let factor = 1_000_000.0

        while index < bytes.count {
            var shift = 0
            var result = 0
            var byte = 0
            repeat {
                guard index < bytes.count else { return coordinates }
                byte = Int(bytes[index]) - 63
                index += 1
                result |= (byte & 0x1F) << shift
                shift += 5
            } while byte >= 0x20
            let deltaLat = (result & 1) != 0 ? ~(result >> 1) : (result >> 1)
            lat += deltaLat

            shift = 0
            result = 0
            repeat {
                guard index < bytes.count else { return coordinates }
                byte = Int(bytes[index]) - 63
                index += 1
                result |= (byte & 0x1F) << shift
                shift += 5
            } while byte >= 0x20
            let deltaLon = (result & 1) != 0 ? ~(result >> 1) : (result >> 1)
            lon += deltaLon

            coordinates.append(CLLocationCoordinate2D(latitude: Double(lat) / factor, longitude: Double(lon) / factor))
        }
        return coordinates
    }
}

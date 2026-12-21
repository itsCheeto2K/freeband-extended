import CoreLocation
import Foundation

/// Parses direct GPS coordinate queries in decimal degrees:
/// - `10.7769, 106.7009`
/// - `10.7769 106.7009`
/// - `10.7769° N, 106.7009° E`
/// Never silently swaps latitude and longitude; rejects NaN, Infinity, and out-of-range values.
enum CoordinateParser {
    static func parse(_ raw: String) -> CLLocationCoordinate2D? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        // Match optional sign, decimal number, optional degree symbol & cardinal direction (N/S then E/W)
        let pattern = #"^\s*([+-]?\d+(?:\.\d+)?)\s*°?\s*([NnSs])?\s*[,\s]\s*([+-]?\d+(?:\.\d+)?)\s*°?\s*([EeWw])?\s*$"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: trimmed, range: NSRange(trimmed.startIndex..., in: trimmed)),
              let latRange = Range(match.range(at: 1), in: trimmed),
              let lonRange = Range(match.range(at: 3), in: trimmed),
              var lat = Double(trimmed[latRange]),
              var lon = Double(trimmed[lonRange]) else {
            return nil
        }

        if let nsRange = Range(match.range(at: 2), in: trimmed) {
            let dir = trimmed[nsRange].uppercased()
            if dir == "S" { lat = -abs(lat) }
            if dir == "N" { lat = abs(lat) }
        }
        if let ewRange = Range(match.range(at: 4), in: trimmed) {
            let dir = trimmed[ewRange].uppercased()
            if dir == "W" { lon = -abs(lon) }
            if dir == "E" { lon = abs(lon) }
        }

        guard lat.isFinite, lon.isFinite,
              (-90.0...90.0).contains(lat),
              (-180.0...180.0).contains(lon) else {
            return nil
        }
        return CLLocationCoordinate2D(latitude: lat, longitude: lon)
    }

    static func asCustomPlace(from raw: String) -> MapPlaceResult? {
        guard let coord = parse(raw) else { return nil }
        let formatted = String(format: "%.6f, %.6f", coord.latitude, coord.longitude)
        let id = ExternalLocationImport.makeStableID(
            resolvedURL: "coord:\(formatted)",
            lat: coord.latitude,
            lon: coord.longitude,
            name: nil
        )
        return MapPlaceResult(
            id: "coord-\(id)",
            name: formatted,
            subtitle: "Tọa độ GPS",
            coordinate: coord,
            category: nil,
            sourceLabel: "Tọa độ"
        )
    }
}

import CoreLocation
import Foundation

/// Three-state coordinate parse result preventing invalid coordinates from ever falling back
/// to normal address search (BUG-022).
enum CoordinateParseResult: Equatable {
    case notCoordinate
    case valid(CLLocationCoordinate2D)
    case invalid(String)

    static func == (lhs: CoordinateParseResult, rhs: CoordinateParseResult) -> Bool {
        switch (lhs, rhs) {
        case (.notCoordinate, .notCoordinate):
            return true
        case (.valid(let a), .valid(let b)):
            return a.latitude == b.latitude && a.longitude == b.longitude
        case (.invalid(let a), .invalid(let b)):
            return a == b
        default:
            return false
        }
    }
}

/// Parses direct GPS coordinate queries in decimal degrees:
/// - `10.7769, 106.7009`
/// - `10.7769 106.7009`
/// - `10.7769° N, 106.7009° E`
/// Never silently swaps latitude and longitude; rejects NaN, Infinity, and out-of-range values.
enum CoordinateParser {
    static let invalidRangeMessage = "Tọa độ không hợp lệ. Vĩ độ phải từ -90 đến 90. Kinh độ phải từ -180 đến 180."

    static func parseResult(_ raw: String) -> CoordinateParseResult {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .notCoordinate }

        // Detect NaN / Infinity coordinate-shaped inputs explicitly
        let lower = trimmed.lowercased()
        let nanInfPattern = #"^\s*(?:nan|[+-]?inf(?:inity)?|[+-]?\d+(?:\.\d+)?)\s*°?\s*[ns]?\s*[,\s]\s*(?:nan|[+-]?inf(?:inity)?|[+-]?\d+(?:\.\d+)?)\s*°?\s*[ew]?\s*$"#
        if let nanRegex = try? NSRegularExpression(pattern: nanInfPattern),
           nanRegex.firstMatch(in: lower, range: NSRange(lower.startIndex..., in: lower)) != nil {
            if lower.contains("nan") || lower.contains("inf") {
                return .invalid(invalidRangeMessage)
            }
        }

        let pattern = #"^\s*([+-]?\d+(?:\.\d+)?)\s*°?\s*([NnSs])?\s*[,\s]\s*([+-]?\d+(?:\.\d+)?)\s*°?\s*([EeWw])?\s*$"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: trimmed, range: NSRange(trimmed.startIndex..., in: trimmed)),
              let latRange = Range(match.range(at: 1), in: trimmed),
              let lonRange = Range(match.range(at: 3), in: trimmed),
              var lat = Double(trimmed[latRange]),
              var lon = Double(trimmed[lonRange]) else {
            return .notCoordinate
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
            return .invalid(invalidRangeMessage)
        }
        return .valid(CLLocationCoordinate2D(latitude: lat, longitude: lon))
    }

    static func parse(_ raw: String) -> CLLocationCoordinate2D? {
        if case .valid(let coord) = parseResult(raw) {
            return coord
        }
        return nil
    }

    static func asCustomPlace(from raw: String) -> MapPlaceResult? {
        guard case .valid(let coord) = parseResult(raw) else { return nil }
        return makePlace(coordinate: coord)
    }

    static func makePlace(coordinate coord: CLLocationCoordinate2D) -> MapPlaceResult {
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

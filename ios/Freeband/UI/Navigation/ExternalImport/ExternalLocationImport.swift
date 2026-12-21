import CoreLocation
import Foundation

/// Type of payload extracted from an external Google Maps share link.
enum ExternalImportType: String, Codable, Equatable {
    case place
    case coordinate
    case address
    case directions
    case unsupported
}

/// Distinguishes trustworthy pin coordinates from camera/viewport coordinates.
enum CoordinateProvenance: String, Codable, Equatable {
    case placePin           // Extracted from !3d<lat>!4d<lng>
    case explicitCoordinate // Extracted from q=, query=, or ll=
    case destination        // Extracted from directions destination=
    case origin             // Extracted from directions origin=
    case cameraViewport     // Extracted from @lat,lng,zoom (never auto-used as destination)
    case geocoded           // Resolved via MKLocalSearch from name/address
    case none
}

enum ExternalImportStatus: String, Codable, Equatable {
    case resolved
    case needsDisambiguation
    case unsupported
    case failed
}

enum ExternalTravelMode: String, Codable, Equatable {
    case driving
    case walking
    case transit
    case twoWheeler
    case bicycling

    var supportedMapKitMode: PlaceTransportMode? {
        switch self {
        case .driving: return .automobile
        case .walking: return .walking
        case .transit: return .transit
        case .twoWheeler, .bicycling: return nil
        }
    }

    var unsupportedNotice: String? {
        switch self {
        case .twoWheeler:
            return "Apple MapKit chưa hỗ trợ dẫn đường xe máy chuyên biệt. Vui lòng chọn Ô tô, Công cộng hoặc Đi bộ."
        case .bicycling:
            return "Apple MapKit chưa hỗ trợ dẫn đường xe đạp tại khu vực này. Vui lòng chọn phương tiện khác."
        default:
            return nil
        }
    }
}

struct ExternalEndpoint: Codable, Equatable {
    let name: String
    let latitude: Double?
    let longitude: Double?
    let provenance: CoordinateProvenance

    var coordinate: CLLocationCoordinate2D? {
        guard let latitude, let longitude else { return nil }
        return CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    var hasTrustedCoordinate: Bool {
        guard coordinate != nil else { return false }
        return provenance != .cameraViewport && provenance != .none
    }
}

/// Normalized external location / directions payload ready for the existing MapKit pipelines.
struct ExternalLocationImport: Codable, Identifiable, Equatable {
    let id: String
    let sourceProvider: String
    let originalURL: String
    let resolvedURL: String?
    let importType: ExternalImportType
    let placeName: String?
    let formattedAddress: String?
    let latitude: Double?
    let longitude: Double?
    let origin: ExternalEndpoint?
    let destination: ExternalEndpoint?
    let waypoints: [ExternalEndpoint]
    let travelMode: ExternalTravelMode?
    let coordinateProvenance: CoordinateProvenance
    let status: ExternalImportStatus
    let errorMessage: String?
    let importedAt: Date

    var coordinate: CLLocationCoordinate2D? {
        guard let latitude, let longitude else { return nil }
        return CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    var hasTrustedCoordinate: Bool {
        guard coordinate != nil else { return false }
        return coordinateProvenance != .cameraViewport && coordinateProvenance != .none
    }

    /// Creates a Custom POI usable even if the place does not exist in Apple Maps database.
    var asCustomMapPlace: MapPlaceResult? {
        guard let coord = coordinate, hasTrustedCoordinate else { return nil }
        let title = placeName?.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedTitle = (title?.isEmpty == false) ? title! : String(format: "%.5f, %.5f", coord.latitude, coord.longitude)
        let subtitle = formattedAddress ?? ""
        return MapPlaceResult(
            id: "gmaps-\(id)",
            name: resolvedTitle,
            subtitle: subtitle,
            coordinate: coord,
            category: nil,
            sourceLabel: sourceProvider
        )
    }

    static func makeStableID(resolvedURL: String, lat: Double?, lon: Double?, name: String?) -> String {
        let base: String
        if let lat, let lon {
            base = String(format: "%.5f,%.5f-%@", lat, lon, (name ?? "").lowercased())
        } else {
            base = resolvedURL.lowercased()
        }
        var hash: UInt64 = 5381
        for byte in base.utf8 {
            hash = ((hash &<< 5) &+ hash) &+ UInt64(byte)
        }
        return String(format: "%016llx", hash)
    }
}

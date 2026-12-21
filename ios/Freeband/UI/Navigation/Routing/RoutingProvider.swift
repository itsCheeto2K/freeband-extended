import CoreLocation
import Foundation
import MapKit

/// Capabilities exposed by a specific routing provider.
struct RoutingCapabilities: Equatable {
    let supportsAlternateRoutes: Bool
    let supportsAvoidTolls: Bool
    let supportsAvoidHighways: Bool
    let supportsMotorcycle: Bool
    let supportsLiveTraffic: Bool
}

enum RoutingError: LocalizedError, Equatable {
    case noGPS
    case serverNotConfigured
    case providerUnavailable(String)
    case noRouteFound
    case unsupportedMode
    case invalidResponse

    var errorDescription: String? {
        switch self {
        case .noGPS:
            return "Cần vị trí GPS hợp lệ để tính tuyến đường."
        case .serverNotConfigured:
            return "Chưa cấu hình URL máy chủ Valhalla cho chế độ Xe máy."
        case .providerUnavailable(let detail):
            return "Không kết nối được máy chủ định tuyến: \(detail)"
        case .noRouteFound:
            return "Không tìm thấy tuyến đường khả dụng."
        case .unsupportedMode:
            return "Phương tiện này chưa được hỗ trợ bởi nhà cung cấp hiện tại."
        case .invalidResponse:
            return "Phản hồi tuyến đường không hợp lệ."
        }
    }
}

enum ValhallaCostingProfile: String, CaseIterable, Identifiable {
    case motorScooter = "motor_scooter"
    case motorcycle = "motorcycle"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .motorScooter: return "Xe tay ga / phổ thông (motor_scooter)"
        case .motorcycle: return "Xe máy / mô tô (motorcycle)"
        }
    }

    var shortTitle: String {
        switch self {
        case .motorScooter: return "motor_scooter"
        case .motorcycle: return "motorcycle"
        }
    }
}

struct NormalizedManeuver: Identifiable, Equatable {
    let id: Int
    let typeCode: Int
    let instruction: String
    let streetNames: [String]
    let beginShapeIndex: Int
    let endShapeIndex: Int
    let distanceMeters: CLLocationDistance
    let endCoordinate: CLLocationCoordinate2D

    static func == (lhs: NormalizedManeuver, rhs: NormalizedManeuver) -> Bool {
        lhs.id == rhs.id &&
        lhs.typeCode == rhs.typeCode &&
        lhs.instruction == rhs.instruction &&
        lhs.distanceMeters == rhs.distanceMeters
    }
}

struct NormalizedRouteLeg: Equatable {
    let distanceMeters: CLLocationDistance
    let durationSeconds: TimeInterval
    let maneuvers: [NormalizedManeuver]
}

/// Provider-independent route model consumed by Route Preview, Active Navigation,
/// and the Redmi Watch 5 Active alert pipeline.
struct NormalizedRoute: Identifiable, Equatable {
    let id: String
    let providerID: String          // "apple_mapkit" | "valhalla"
    let transportMode: PlaceTransportMode
    let polyline: MKPolyline
    let distanceMeters: CLLocationDistance
    let expectedTravelTime: TimeInterval
    let summaryName: String
    let legs: [NormalizedRouteLeg]
    let dataProvenance: String
    let sampledPoints: [CLLocationCoordinate2D]

    var maneuvers: [NormalizedManeuver] {
        legs.flatMap(\.maneuvers)
    }

    static func == (lhs: NormalizedRoute, rhs: NormalizedRoute) -> Bool {
        lhs.id == rhs.id && lhs.providerID == rhs.providerID
    }

    static func makeStableID(
        providerID: String,
        distance: CLLocationDistance,
        duration: TimeInterval,
        polyline: MKPolyline
    ) -> String {
        let count = polyline.pointCount
        let pts = polyline.points()
        let start = count > 0 ? pts[0].coordinate : CLLocationCoordinate2D()
        let mid = count > 0 ? pts[count / 2].coordinate : CLLocationCoordinate2D()
        let end = count > 0 ? pts[count - 1].coordinate : CLLocationCoordinate2D()
        return String(
            format: "%@-%.0f-%.0f-%.4f,%.4f-%.4f,%.4f-%.4f,%.4f",
            providerID, distance, duration,
            start.latitude, start.longitude,
            mid.latitude, mid.longitude,
            end.latitude, end.longitude
        )
    }

    static func samplePoints(from polyline: MKPolyline, count: Int = 9) -> [CLLocationCoordinate2D] {
        let total = polyline.pointCount
        guard total > 0 else { return [] }
        let pts = polyline.points()
        return (0..<count).map { i in
            let idx = min(total - 1, Int(Double(i) / Double(max(count - 1, 1)) * Double(total - 1)))
            return pts[idx].coordinate
        }
    }
}

protocol RoutingProvider {
    var providerID: String { get }
    var capabilities: RoutingCapabilities { get }

    func calculateRoutes(
        from origin: CLLocationCoordinate2D,
        to destination: CLLocationCoordinate2D,
        mode: PlaceTransportMode,
        avoidTolls: Bool,
        avoidHighways: Bool,
        alternates: Bool
    ) async throws -> [NormalizedRoute]
}

/// Converts Valhalla structured numeric `maneuver.type` (0–43) + raw OSM `street_names`
/// into crisp Vietnamese guidance without depending on Valhalla narrative strings or translation APIs.
enum VietnameseManeuverFormatter {
    static func format(typeCode: Int, streetNames: [String]) -> String {
        let action = actionText(for: typeCode)
        let street = streetNames.first?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !street.isEmpty {
            return "\(action) vào \(street)"
        }
        return action
    }

    static func actionText(for typeCode: Int) -> String {
        switch typeCode {
        case 1, 2, 3: return "Bắt đầu đi"
        case 4, 5, 6: return "Đến nơi"
        case 7, 8: return "Đi thẳng"
        case 9: return "Chếch phải"
        case 10: return "Rẽ phải"
        case 11: return "Rẽ gắt phải"
        case 12, 13: return "Quay đầu"
        case 14: return "Rẽ gắt trái"
        case 15: return "Rẽ trái"
        case 16: return "Chếch trái"
        case 17, 18, 19: return "Lên nhánh đường"
        case 20, 21: return "Ra nhánh đường"
        case 22: return "Đi thẳng"
        case 23: return "Giữ phải"
        case 24: return "Giữ trái"
        case 25: return "Nhập làn"
        case 26: return "Vào vòng xoay"
        case 27: return "Ra khỏi vòng xoay"
        case 28, 29: return "Lên phà"
        case 37, 38: return "Nhập làn"
        default: return "Tiếp tục đi"
        }
    }
}

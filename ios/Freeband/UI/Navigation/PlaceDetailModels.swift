import CoreLocation
import MapKit
import SwiftUI
import UIKit

/// Visual tokens matching `mediumsheet.svg` and `expandedsheet.svg`.
enum PlaceDetailTheme {
    static let sheetBackground = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(hex: 0x141414) : UIColor(hex: 0xFFFFFF)
    })
    static let cardBackground = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(hex: 0x232628) : UIColor(hex: 0xF3F4F6)
    })
    static let iconButtonBackground = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(hex: 0x333333) : UIColor(hex: 0xE5E7EB)
    })
    static let grabIndicator = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(hex: 0x777777) : UIColor(hex: 0xC4C4C4)
    })
    static let brightTeal = Color(hex: 0x5ABACB)
    static let brightTealText = Color(hex: 0x092B32)
    static let darkTeal = Color(hex: 0x00414A)
    static let darkTealText = Color(hex: 0xC4F2FA)
    static let selectedPinRed = Color(hex: 0xEF4444)
    static let selectedPinInner = Color(hex: 0x862525)
}

/// Three snap heights for the non-dimming Place Detail Bottom Sheet.
enum PlaceSheetDetent: CaseIterable, Equatable {
    case collapsed
    case medium
    case expanded

    func heightFraction() -> CGFloat {
        switch self {
        case .collapsed: return 0.23
        case .medium: return 0.48
        case .expanded: return 0.92
        }
    }
}

/// Tabs shown only when backed by real Apple MapKit data.
enum PlaceDetailTab: String, Identifiable, Equatable {
    case overview
    case info

    var id: String { rawValue }

    var title: String {
        switch self {
        case .overview: return "Tổng quan"
        case .info: return "Thông tin"
        }
    }
}

/// Supported transport modes (`automobile`/`walking`/`transit` via Apple MapKit; `motorcycle` via Valhalla).
enum PlaceTransportMode: String, CaseIterable, Identifiable {
    case automobile
    case motorcycle
    case walking
    case transit

    var id: String { rawValue }

    var title: String {
        switch self {
        case .automobile: return "Ô tô"
        case .motorcycle: return "Xe máy"
        case .walking: return "Đi bộ"
        case .transit: return "Công cộng"
        }
    }

    var systemImage: String {
        switch self {
        case .automobile: return "car.fill"
        case .motorcycle: return "scooter"
        case .walking: return "figure.walk"
        case .transit: return "tram.fill"
        }
    }

    var mkType: MKDirectionsTransportType? {
        switch self {
        case .automobile: return .automobile
        case .motorcycle: return nil
        case .walking: return .walking
        case .transit: return .transit
        }
    }
}

struct PlaceRoutePreview: Equatable {
    let transportMode: PlaceTransportMode
    let route: MKRoute
    let distanceMeters: CLLocationDistance
    let expectedTravelTime: TimeInterval

    static func == (lhs: PlaceRoutePreview, rhs: PlaceRoutePreview) -> Bool {
        lhs.transportMode == rhs.transportMode &&
        lhs.distanceMeters == rhs.distanceMeters &&
        lhs.expectedTravelTime == rhs.expectedTravelTime
    }

    var formattedDistance: String {
        if distanceMeters < 1000 {
            return String(format: "%.0f m", distanceMeters)
        }
        return String(format: "%.1f km", distanceMeters / 1000)
    }

    var formattedDuration: String {
        let minutes = max(1, Int((expectedTravelTime / 60).rounded()))
        if minutes < 60 {
            return "\(minutes) phút"
        }
        let hours = minutes / 60
        let remaining = minutes % 60
        return remaining == 0 ? "\(hours) giờ" : "\(hours) giờ \(remaining) phút"
    }
}

/// Real Apple MapKit metadata for a selected place (no mock ratings, reviews, or hours).
struct PlaceDetails: Equatable {
    let id: String
    let name: String
    let address: String
    let categoryTitle: String?
    let coordinate: CLLocationCoordinate2D
    let phoneNumber: String?
    let websiteURL: URL?
    let timeZoneIdentifier: String?
    let sourceLabel: String?
    let mapItem: MKMapItem?

    init(
        id: String,
        name: String,
        address: String,
        categoryTitle: String?,
        coordinate: CLLocationCoordinate2D,
        phoneNumber: String?,
        websiteURL: URL?,
        timeZoneIdentifier: String?,
        sourceLabel: String? = nil,
        mapItem: MKMapItem?
    ) {
        self.id = id
        self.name = name
        self.address = address
        self.categoryTitle = categoryTitle
        self.coordinate = coordinate
        self.phoneNumber = phoneNumber
        self.websiteURL = websiteURL
        self.timeZoneIdentifier = timeZoneIdentifier
        self.sourceLabel = sourceLabel
        self.mapItem = mapItem
    }

    static func == (lhs: PlaceDetails, rhs: PlaceDetails) -> Bool {
        lhs.id == rhs.id &&
        lhs.name == rhs.name &&
        lhs.address == rhs.address &&
        lhs.phoneNumber == rhs.phoneNumber &&
        lhs.websiteURL == rhs.websiteURL
    }

    var formattedCoordinates: String {
        String(format: "%.6f, %.6f", coordinate.latitude, coordinate.longitude)
    }

    var appleMapsURL: URL? {
        guard let encoded = name.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) else {
            return nil
        }
        return URL(string: "http://maps.apple.com/?ll=\(coordinate.latitude),\(coordinate.longitude)&q=\(encoded)")
    }

    var shareText: String {
        var parts = [name]
        if !address.isEmpty { parts.append(address) }
        if let url = appleMapsURL { parts.append(url.absoluteString) }
        return parts.joined(separator: "\n")
    }

    var hasAdditionalInfo: Bool {
        !address.isEmpty || phoneNumber != nil || websiteURL != nil || timeZoneIdentifier != nil
    }
}

extension MKPointOfInterestCategory {
    var freebandVietnameseName: String {
        switch self {
        case .restaurant: return "Nhà hàng"
        case .cafe: return "Quán cà phê"
        case .bakery: return "Tiệm bánh"
        case .hotel: return "Khách sạn"
        case .hospital: return "Bệnh viện"
        case .pharmacy: return "Nhà thuốc"
        case .gasStation: return "Trạm xăng"
        case .parking: return "Bãi đỗ xe"
        case .store: return "Cửa hàng"
        case .bank: return "Ngân hàng"
        case .atm: return "ATM"
        case .school: return "Trường học"
        case .university: return "Đại học"
        case .park: return "Công viên"
        case .airport: return "Sân bay"
        case .publicTransport: return "Giao thông công cộng"
        case .museum: return "Bảo tàng"
        case .theater: return "Nhà hát"
        case .movieTheater: return "Rạp chiếu phim"
        case .fitnessCenter: return "Phòng tập"
        default: return rawValue.replacingOccurrences(of: "MKPOICategory", with: "")
        }
    }
}

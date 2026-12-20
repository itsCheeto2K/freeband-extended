import MapKit
import SwiftUI
import UIKit

/// Colors dedicated to the Map Layers button, sheet, and active selection states.
enum MapLayersTheme {
    /// Deep teal floating button fill suited for Dark Mode.
    static let buttonFill = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(hex: 0x164E54) : UIColor(hex: 0x0F766E)
    })
    /// Teal border & active text accent inside the bottom sheet.
    static let tealAccent = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(hex: 0x4DD0E1) : UIColor(hex: 0x0F766E)
    })
    /// Sheet surface matching `#2C2D30` in Dark Mode.
    static let sheetBackground = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(hex: 0x2C2D30) : UIColor(hex: 0xF7F8FA)
    })
    /// Subtle tile/button fill inside the sheet.
    static let closeButtonFill = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor.white.withAlphaComponent(0.12)
            : UIColor.black.withAlphaComponent(0.08)
    })
}

/// Base map types natively supported by Apple MapKit on iOS 17+.
/// (MapKit does not expose a separate topographic Terrain base map, so Hybrid is provided instead.)
enum MapStyleOption: String, CaseIterable, Identifiable {
    case standard
    case imagery
    case hybrid

    var id: String { rawValue }

    var title: String {
        switch self {
        case .standard: return "Mặc định"
        case .imagery: return "Vệ tinh"
        case .hybrid: return "Kết hợp"
        }
    }

    var supportsTraffic: Bool {
        self != .imagery
    }
}

/// Map detail options genuinely backed by Apple MapKit APIs on iOS 17+.
/// (Cycling, Air Quality, Wildfires, and a separate transit-line overlay are not exposed by MapKit.)
enum MapLayerOption: String, CaseIterable, Identifiable {
    case traffic
    case buildings3D
    case pointsOfInterest
    case lookAround

    var id: String { rawValue }

    var title: String {
        switch self {
        case .traffic: return "Giao thông"
        case .buildings3D: return "Tòa nhà 3D"
        case .pointsOfInterest: return "Địa điểm"
        case .lookAround: return "Xem phố"
        }
    }
}

/// Persisted map appearance preferences using UserDefaults / AppStorage keys.
@MainActor
final class MapPreferences: ObservableObject {
    @AppStorage("freeband.map.style") private var storedStyle: String = MapStyleOption.standard.rawValue
    @AppStorage("freeband.map.traffic") var showsTraffic: Bool = false {
        willSet { objectWillChange.send() }
    }
    @AppStorage("freeband.map.buildings3D") var shows3DBuildings: Bool = true {
        willSet { objectWillChange.send() }
    }
    @AppStorage("freeband.map.poi") var showsPOI: Bool = true {
        willSet { objectWillChange.send() }
    }

    var styleOption: MapStyleOption {
        get { MapStyleOption(rawValue: storedStyle) ?? .standard }
        set {
            guard newValue.rawValue != storedStyle else { return }
            objectWillChange.send()
            storedStyle = newValue.rawValue
        }
    }

    var mapStyle: MapStyle {
        let elevation: MapStyle.Elevation = shows3DBuildings ? .realistic : .flat
        let poi: PointOfInterestCategories = showsPOI ? .all : .excludingAll
        switch styleOption {
        case .standard:
            return .standard(elevation: elevation, pointsOfInterest: poi, showsTraffic: showsTraffic)
        case .imagery:
            return .imagery(elevation: elevation)
        case .hybrid:
            return .hybrid(elevation: elevation, pointsOfInterest: poi, showsTraffic: showsTraffic)
        }
    }

    func isEnabled(_ layer: MapLayerOption) -> Bool {
        switch layer {
        case .traffic: return showsTraffic && styleOption.supportsTraffic
        case .buildings3D: return shows3DBuildings
        case .pointsOfInterest: return showsPOI
        case .lookAround: return false
        }
    }

    func toggle(_ layer: MapLayerOption) {
        switch layer {
        case .traffic:
            if !styleOption.supportsTraffic {
                styleOption = .hybrid
                showsTraffic = true
            } else {
                showsTraffic.toggle()
            }
        case .buildings3D:
            shows3DBuildings.toggle()
        case .pointsOfInterest:
            showsPOI.toggle()
        case .lookAround:
            break
        }
    }
}

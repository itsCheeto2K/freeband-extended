import Foundation

/// Classified search input routed in strict priority order:
/// 1. Google Maps URL
/// 2. Plus Code (Open Location Code)
/// 3. GPS Coordinates
/// 4. Normal place name / address
enum SearchInputKind {
    case googleMapsURL(URL)
    case plusCode(PlusCodeInput)
    case coordinates(MapPlaceResult)
    case textQuery(String)
}

enum SearchInputRouter {
    static func classify(_ raw: String) -> SearchInputKind {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)

        // 1. URL (Google Maps share link or web link)
        if let url = GoogleMapsURLResolver.extractFirstURL(from: trimmed),
           GoogleMapsURLResolver.isAllowedGoogleMapsURL(url) {
            return .googleMapsURL(url)
        }

        // 2. Open Location Code (Plus Code)
        if let plusCode = OpenLocationCode.extractComponents(from: trimmed) {
            return .plusCode(plusCode)
        }

        // 3. Direct GPS decimal coordinates
        if let coordPlace = CoordinateParser.asCustomPlace(from: trimmed) {
            return .coordinates(coordPlace)
        }

        // 4. Normal place name or address search
        return .textQuery(trimmed)
    }
}

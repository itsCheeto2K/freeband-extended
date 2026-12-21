import Foundation

/// Classified search input routed in strict priority order:
/// 1. Google Maps URL
/// 2. Plus Code (Open Location Code)
/// 3. GPS Coordinates (valid OR invalid — invalid never falls back to normal search)
/// 4. Exact Category Intent (e.g. "Nhà hàng", "Quán ăn", "nha hang", "quan an gần đây")
/// 5. Normal place name / address (e.g. "Nhà hàng Hoa Sứ", "Highlands Coffee Nguyễn Tri Phương")
enum SearchInputKind {
    case googleMapsURL(URL)
    case plusCode(PlusCodeInput)
    case coordinates(MapPlaceResult)
    case invalidCoordinate(String)
    case category(MapQuickCategory)
    case textQuery(String)
}

enum SearchInputRouter {
    /// Exact normalized aliases (diacritics folded, lowercase, optional trailing "gan day").
    /// Business names containing a category word (e.g. "Nhà hàng Hoa Sứ") are NOT matched here.
    private static let exactCategoryAliases: [String: MapQuickCategory] = [
        "nha hang": .restaurant,
        "quan an": .restaurant,
        "restaurant": .restaurant,
        "ca phe": .cafe,
        "quan ca phe": .cafe,
        "cafe": .cafe,
        "coffee": .cafe,
        "cua hang tien loi": .convenience,
        "tien loi": .convenience,
        "sieu thi": .supermarket,
        "mua sam": .shopping,
        "tram xang": .gasStation,
        "cay xang": .gasStation,
        "nha thuoc": .pharmacy,
        "tiem thuoc": .pharmacy,
        "benh vien": .hospital,
        "atm": .atm,
        "bai do xe": .parking,
        "bai giu xe": .parking,
        "khach san": .hotel
    ]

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

        // 3. Direct GPS decimal coordinates (never fall back when coordinate-shaped input is invalid)
        switch CoordinateParser.parseResult(trimmed) {
        case .valid(let coord):
            return .coordinates(CoordinateParser.makePlace(coordinate: coord))
        case .invalid(let message):
            return .invalidCoordinate(message)
        case .notCoordinate:
            break
        }

        // 4. Exact category search intent (diacritics-insensitive, strips optional "gan day")
        if let matchedCategory = matchExactCategory(trimmed) {
            return .category(matchedCategory)
        }

        // 5. Normal place name or address search
        return .textQuery(trimmed)
    }

    static func matchExactCategory(_ raw: String) -> MapQuickCategory? {
        var normalized = normalize(raw)
        if normalized.hasSuffix(" gan day") {
            normalized = String(normalized.dropLast(" gan day".count)).trimmingCharacters(in: .whitespaces)
        }
        return exactCategoryAliases[normalized]
    }

    static func normalize(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: "đ", with: "d")
            .folding(options: .diacriticInsensitive, locale: Locale(identifier: "vi_VN"))
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }
}

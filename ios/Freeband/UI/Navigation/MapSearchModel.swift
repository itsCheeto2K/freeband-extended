import Combine
import MapKit
import SwiftUI
import UIKit

/// Dynamic colors inspired by Google Maps iOS Dark Mode while remaining readable in Light Mode.
enum MapSearchTheme {
    static let surface = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(hex: 0x303134) : UIColor(hex: 0xFFFFFF)
    })
    static let overlayBackground = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(hex: 0x1F1F21) : UIColor(hex: 0xF5F6F8)
    })
    static let placeholder = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(hex: 0xA8A8A8) : UIColor(hex: 0x5F6368)
    })
    static let chipText = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(hex: 0xE8EAED) : UIColor(hex: 0x202124)
    })
    static let secondaryText = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(hex: 0x9AA0A6) : UIColor(hex: 0x5F6368)
    })
    static let divider = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor.white.withAlphaComponent(0.10)
            : UIColor.black.withAlphaComponent(0.08)
    })
    static let shadow = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor.black.withAlphaComponent(0.42)
            : UIColor.black.withAlphaComponent(0.16)
    })
    static let accent = Color(hex: 0x4A90E2)
    static let selectedChipSurface = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(hex: 0x243447) : UIColor(hex: 0xE8F1FD)
    })
}

enum MapQuickCategory: String, CaseIterable, Identifiable {
    case restaurant
    case cafe
    case convenience
    case supermarket
    case shopping
    case gasStation
    case pharmacy
    case hospital
    case atm
    case parking
    case hotel

    var id: String { rawValue }

    var title: String {
        switch self {
        case .restaurant: return "Nhà hàng"
        case .cafe: return "Quán cà phê"
        case .convenience: return "Tiện lợi"
        case .supermarket: return "Siêu thị"
        case .shopping: return "Mua sắm"
        case .gasStation: return "Trạm xăng"
        case .pharmacy: return "Nhà thuốc"
        case .hospital: return "Bệnh viện"
        case .atm: return "ATM"
        case .parking: return "Bãi đỗ xe"
        case .hotel: return "Khách sạn"
        }
    }

    var systemImage: String {
        switch self {
        case .restaurant: return "fork.knife"
        case .cafe: return "cup.and.saucer.fill"
        case .convenience: return "storefront.fill"
        case .supermarket: return "cart.fill"
        case .shopping: return "bag.fill"
        case .gasStation: return "fuelpump.fill"
        case .pharmacy: return "pills.fill"
        case .hospital: return "cross.case.fill"
        case .atm: return "banknote.fill"
        case .parking: return "parkingsign.circle.fill"
        case .hotel: return "bed.double.fill"
        }
    }

    var poiCategories: [MKPointOfInterestCategory] {
        switch self {
        case .restaurant: return [.restaurant]
        case .cafe: return [.cafe, .bakery]
        case .convenience: return [.store]
        case .supermarket: return [.foodMarket]
        case .shopping: return [.store]
        case .gasStation: return [.gasStation]
        case .pharmacy: return [.pharmacy]
        case .hospital: return [.hospital]
        case .atm: return [.atm, .bank]
        case .parking: return [.parking]
        case .hotel: return [.hotel]
        }
    }
}

enum SavedPlaceLabel: String, Codable, CaseIterable, Identifiable {
    case home
    case work
    case favorite

    var id: String { rawValue }

    var title: String {
        switch self {
        case .home: return "Nhà"
        case .work: return "Nơi làm việc"
        case .favorite: return "Yêu thích"
        }
    }

    var systemImage: String {
        switch self {
        case .home: return "house.fill"
        case .work: return "briefcase.fill"
        case .favorite: return "bookmark.fill"
        }
    }
}

struct StoredPlace: Codable, Identifiable, Equatable {
    var id: String
    var name: String
    var subtitle: String
    var latitude: Double
    var longitude: Double
    var label: SavedPlaceLabel

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    init(
        id: String = UUID().uuidString,
        name: String,
        subtitle: String,
        latitude: Double,
        longitude: Double,
        label: SavedPlaceLabel = .favorite
    ) {
        self.id = id
        self.name = name
        self.subtitle = subtitle
        self.latitude = latitude
        self.longitude = longitude
        self.label = label
    }

    init(mapItem: MKMapItem, label: SavedPlaceLabel = .favorite) {
        let coord = mapItem.placemark.coordinate
        let title = mapItem.name ?? mapItem.placemark.title ?? "Địa điểm"
        let detail = mapItem.placemark.title ?? ""
        self.id = "\(title)-\(String(format: "%.5f", coord.latitude))-\(String(format: "%.5f", coord.longitude))"
        self.name = title
        self.subtitle = detail
        self.latitude = coord.latitude
        self.longitude = coord.longitude
        self.label = label
    }

    // Backward-compatible decoding for places saved before `label` existed.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        subtitle = try container.decode(String.self, forKey: .subtitle)
        latitude = try container.decode(Double.self, forKey: .latitude)
        longitude = try container.decode(Double.self, forKey: .longitude)
        label = try container.decodeIfPresent(SavedPlaceLabel.self, forKey: .label) ?? .favorite
    }
}

struct SearchHistoryEntry: Codable, Identifiable, Equatable {
    var id: String
    var query: String
    var subtitle: String
    var timestamp: Date
    var latitude: Double?
    var longitude: Double?
    var searchType: String?

    init(
        id: String = UUID().uuidString,
        query: String,
        subtitle: String = "",
        timestamp: Date = Date(),
        latitude: Double? = nil,
        longitude: Double? = nil,
        searchType: String? = nil
    ) {
        self.id = id
        self.query = query
        self.subtitle = subtitle
        self.timestamp = timestamp
        self.latitude = latitude
        self.longitude = longitude
        self.searchType = searchType
    }
}

struct MapPlaceResult: Identifiable, Hashable {
    let id: String
    let name: String
    let subtitle: String
    let coordinate: CLLocationCoordinate2D
    let category: MapQuickCategory?
    let sourceLabel: String?

    var asStoredPlace: StoredPlace {
        StoredPlace(id: id, name: name, subtitle: subtitle, latitude: coordinate.latitude, longitude: coordinate.longitude)
    }

    init(
        id: String,
        name: String,
        subtitle: String,
        coordinate: CLLocationCoordinate2D,
        category: MapQuickCategory? = nil,
        sourceLabel: String? = nil
    ) {
        self.id = id
        self.name = name
        self.subtitle = subtitle
        self.coordinate = coordinate
        self.category = category
        self.sourceLabel = sourceLabel
    }

    init(mapItem: MKMapItem, category: MapQuickCategory? = nil, sourceLabel: String? = nil) {
        let coord = mapItem.placemark.coordinate
        let title = mapItem.name ?? mapItem.placemark.title ?? "Địa điểm"
        let detail = mapItem.placemark.title ?? ""
        self.id = "\(title)-\(String(format: "%.5f", coord.latitude))-\(String(format: "%.5f", coord.longitude))"
        self.name = title
        self.subtitle = detail
        self.coordinate = coord
        self.category = category
        self.sourceLabel = sourceLabel
    }

    init(stored: StoredPlace, sourceLabel: String? = nil) {
        self.id = stored.id
        self.name = stored.name
        self.subtitle = stored.subtitle
        self.coordinate = stored.coordinate
        self.category = nil
        self.sourceLabel = sourceLabel
    }

    static func == (lhs: MapPlaceResult, rhs: MapPlaceResult) -> Bool {
        lhs.id == rhs.id
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}

/// Real MapKit search engine (autocomplete + regional search) with local history & saved places.
@MainActor
final class MapSearchModel: NSObject, ObservableObject, MKLocalSearchCompleterDelegate {
    @Published var query = "" {
        didSet { updateCompleter(for: query) }
    }
    @Published private(set) var completions: [MKLocalSearchCompletion] = []
    @Published private(set) var results: [MapPlaceResult] = []
    @Published var selectedPlace: MapPlaceResult?
    @Published var selectedCategory: MapQuickCategory?
    @Published private(set) var isSearching = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var history: [SearchHistoryEntry] = []
    @Published private(set) var savedPlaces: [StoredPlace] = []
    @Published var showSearchThisArea = false

    private var lastCategorySearchCenter: CLLocationCoordinate2D?
    private var lastTextSearchQuery: String?
    private var debounceTask: Task<Void, Never>?

    var currentRegion: MKCoordinateRegion? {
        didSet {
            if let region = currentRegion {
                completer.region = region
                updateSearchThisAreaVisibility(for: region.center)
            }
        }
    }

    private let completer = MKLocalSearchCompleter()
    private var activeSearch: MKLocalSearch?
    private var searchGeneration: UInt64 = 0

    private static let historyKey = "freeband.map.searchHistory"
    private static let savedKey = "freeband.map.savedPlaces"
    private static let maxHistory = 50
    private static let debounceNanoseconds: UInt64 = 280_000_000 // 280 ms

    override init() {
        super.init()
        completer.delegate = self
        completer.resultTypes = [.address, .pointOfInterest]
        loadPersistence()
    }

    func updateCompleter(for text: String) {
        debounceTask?.cancel()
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        errorMessage = nil
        if trimmed.isEmpty {
            completions = []
            completer.queryFragment = ""
            return
        }
        debounceTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: Self.debounceNanoseconds)
            guard !Task.isCancelled, let self else { return }
            self.completer.queryFragment = trimmed
        }
    }

    func search(query: String, completion: (() -> Void)? = nil) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        selectedCategory = nil
        lastTextSearchQuery = trimmed
        lastCategorySearchCenter = currentRegion?.center
        showSearchThisArea = false
        addHistory(query: trimmed, searchType: "text")
        runLocalSearch(naturalLanguageQuery: trimmed, category: nil, selectFirst: true, completion: completion)
    }

    func search(completion item: MKLocalSearchCompletion, onDone: (() -> Void)? = nil) {
        addHistory(query: item.title, subtitle: item.subtitle)
        selectedCategory = nil
        let request = MKLocalSearch.Request(completion: item)
        if let region = currentRegion {
            request.region = region
        }
        execute(request: request, category: nil, selectFirst: true, onDone: onDone)
    }

    /// Searches genuine POIs of the selected category using `MKLocalPointsOfInterestRequest`
    /// and `MKPointOfInterestFilter`, strictly filtered and sorted by distance.
    /// Never auto-selects the first result and never moves the camera.
    func toggleCategory(_ category: MapQuickCategory, userLocation: CLLocation?, isFollowingUser: Bool) {
        if selectedCategory == category {
            clearSearch()
            return
        }
        selectedCategory = category
        selectedPlace = nil
        showSearchThisArea = false

        if isFollowingUser, let userLocation {
            runCategorySearch(
                category: category,
                center: userLocation.coordinate,
                initialRadius: 2000,
                maxRadius: 5000,
                sortReference: userLocation
            )
        } else if let region = currentRegion {
            let radius = Self.radius(for: region, maxRadius: 10000)
            let centerLoc = CLLocation(latitude: region.center.latitude, longitude: region.center.longitude)
            runCategorySearch(
                category: category,
                center: region.center,
                initialRadius: radius,
                maxRadius: radius,
                sortReference: userLocation ?? centerLoc
            )
        } else if let userLocation {
            runCategorySearch(
                category: category,
                center: userLocation.coordinate,
                initialRadius: 2000,
                maxRadius: 5000,
                sortReference: userLocation
            )
        } else {
            errorMessage = "Không tìm thấy địa điểm trong khu vực này"
            results = []
        }
    }

    func searchCategoryInCurrentArea(userLocation: CLLocation?) {
        guard let region = currentRegion else { return }
        showSearchThisArea = false
        selectedPlace = nil
        if let category = selectedCategory {
            let radius = Self.radius(for: region, maxRadius: 10000)
            let centerLoc = CLLocation(latitude: region.center.latitude, longitude: region.center.longitude)
            runCategorySearch(
                category: category,
                center: region.center,
                initialRadius: radius,
                maxRadius: radius,
                sortReference: userLocation ?? centerLoc
            )
        } else if let textQuery = lastTextSearchQuery, !textQuery.isEmpty {
            lastCategorySearchCenter = region.center
            runLocalSearch(naturalLanguageQuery: textQuery, category: nil, selectFirst: false, completion: nil)
        }
    }

    func selectStoredPlace(_ place: StoredPlace) {
        let result = MapPlaceResult(stored: place)
        selectedCategory = nil
        showSearchThisArea = false
        results = [result]
        selectedPlace = result
        addHistory(query: place.name, subtitle: place.subtitle)
    }

    func clearSearch() {
        searchGeneration &+= 1
        activeSearch?.cancel()
        activeSearch = nil
        selectedCategory = nil
        selectedPlace = nil
        showSearchThisArea = false
        lastCategorySearchCenter = nil
        results = []
        errorMessage = nil
        isSearching = false
    }

    func isSaved(_ place: MapPlaceResult) -> Bool {
        savedPlaces.contains(where: { $0.id == place.id })
    }

    func toggleSaved(_ place: MapPlaceResult) {
        if let index = savedPlaces.firstIndex(where: { $0.id == place.id }) {
            savedPlaces.remove(at: index)
        } else {
            savedPlaces.insert(place.asStoredPlace, at: 0)
        }
        savePlaces()
    }

    func updateSavedPlace(id: String, name: String, label: SavedPlaceLabel) {
        guard let index = savedPlaces.firstIndex(where: { $0.id == id }) else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            savedPlaces[index].name = trimmed
        }
        // Only one place should hold pinned Home or Work at a time.
        if label == .home || label == .work {
            for i in savedPlaces.indices where i != index && savedPlaces[i].label == label {
                savedPlaces[i].label = .favorite
            }
        }
        savedPlaces[index].label = label
        if let current = selectedPlace, current.id == id {
            selectedPlace = MapPlaceResult(stored: savedPlaces[index])
        }
        savePlaces()
    }

    func removeSavedPlace(id: String) {
        savedPlaces.removeAll { $0.id == id }
        savePlaces()
    }

    func removeHistory(_ entry: SearchHistoryEntry) {
        history.removeAll { $0.id == entry.id }
        saveHistory()
    }

    func clearHistory() {
        history.removeAll()
        saveHistory()
    }

    // MARK: - MKLocalSearchCompleterDelegate

    nonisolated func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        let items = completer.results
        Task { @MainActor in
            guard !self.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                self.completions = []
                return
            }
            // Deduplicate suggestions by normalized title + subtitle
            var seen = Set<String>()
            var unique: [MKLocalSearchCompletion] = []
            for item in items {
                let key = "\(item.title.lowercased())|\(item.subtitle.lowercased())"
                if seen.insert(key).inserted {
                    unique.append(item)
                }
            }
            self.completions = unique
        }
    }

    nonisolated func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: Error) {
        Task { @MainActor in
            self.completions = []
        }
    }

    // MARK: - Private

    private func runCategorySearch(
        category: MapQuickCategory,
        center: CLLocationCoordinate2D,
        initialRadius: CLLocationDistance,
        maxRadius: CLLocationDistance,
        sortReference: CLLocation
    ) {
        searchGeneration &+= 1
        let generation = searchGeneration
        activeSearch?.cancel()
        isSearching = true
        errorMessage = nil
        lastCategorySearchCenter = center

        let request = MKLocalPointsOfInterestRequest(center: center, radius: initialRadius)
        request.pointOfInterestFilter = MKPointOfInterestFilter(including: category.poiCategories)

        #if DEBUG
        print(String(
            format: "[POI SEARCH] category=%@ center=(%.6f, %.6f) radius=%.0fm",
            category.rawValue, center.latitude, center.longitude, initialRadius
        ))
        #endif

        let search = MKLocalSearch(request: request)
        activeSearch = search
        let centerLocation = CLLocation(latitude: center.latitude, longitude: center.longitude)

        search.start { [weak self] response, error in
            Task { @MainActor in
                guard let self, self.searchGeneration == generation else { return }
                if let error {
                    #if DEBUG
                    print("[POI SEARCH] error=\(error.localizedDescription)")
                    #endif
                    if initialRadius < maxRadius {
                        self.runCategorySearch(
                            category: category,
                            center: center,
                            initialRadius: maxRadius,
                            maxRadius: maxRadius,
                            sortReference: sortReference
                        )
                        return
                    }
                    self.isSearching = false
                    self.results = []
                    self.errorMessage = "Không tìm thấy địa điểm trong khu vực này"
                    return
                }

                // Strictly keep only POIs inside the requested radius.
                let items = (response?.mapItems ?? []).filter { item in
                    let itemLoc = CLLocation(
                        latitude: item.placemark.coordinate.latitude,
                        longitude: item.placemark.coordinate.longitude
                    )
                    return itemLoc.distance(from: centerLocation) <= initialRadius * 1.15
                }

                if items.isEmpty && initialRadius < maxRadius {
                    self.runCategorySearch(
                        category: category,
                        center: center,
                        initialRadius: maxRadius,
                        maxRadius: maxRadius,
                        sortReference: sortReference
                    )
                    return
                }

                let sorted = items
                    .sorted { a, b in
                        let locA = CLLocation(latitude: a.placemark.coordinate.latitude, longitude: a.placemark.coordinate.longitude)
                        let locB = CLLocation(latitude: b.placemark.coordinate.latitude, longitude: b.placemark.coordinate.longitude)
                        return locA.distance(from: sortReference) < locB.distance(from: sortReference)
                    }
                    .map { MapPlaceResult(mapItem: $0, category: category) }

                #if DEBUG
                print("[POI SEARCH] found=\(sorted.count) category=\(category.rawValue)")
                for item in sorted.prefix(5) {
                    let loc = CLLocation(latitude: item.coordinate.latitude, longitude: item.coordinate.longitude)
                    print(String(format: "  - %@ (%.0fm)", item.name, loc.distance(from: sortReference)))
                }
                #endif

                self.isSearching = false
                self.results = sorted
                if sorted.isEmpty {
                    self.errorMessage = "Không tìm thấy địa điểm trong khu vực này"
                }
            }
        }
    }

    private func updateSearchThisAreaVisibility(for newCenter: CLLocationCoordinate2D) {
        guard (selectedCategory != nil || lastTextSearchQuery != nil),
              let lastCenter = lastCategorySearchCenter else {
            showSearchThisArea = false
            return
        }
        let a = CLLocation(latitude: lastCenter.latitude, longitude: lastCenter.longitude)
        let b = CLLocation(latitude: newCenter.latitude, longitude: newCenter.longitude)
        if b.distance(from: a) > 350 {
            showSearchThisArea = true
        }
    }

    private static func radius(for region: MKCoordinateRegion, maxRadius: CLLocationDistance) -> CLLocationDistance {
        let halfLatMeters = region.span.latitudeDelta * 111_000 / 2
        let halfLonMeters = region.span.longitudeDelta * 111_000 * cos(region.center.latitude * .pi / 180) / 2
        let computed = max(halfLatMeters, halfLonMeters)
        return min(max(computed, 800), maxRadius)
    }

    private func runLocalSearch(
        naturalLanguageQuery: String,
        category: MapQuickCategory?,
        selectFirst: Bool,
        completion: (() -> Void)?
    ) {
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = naturalLanguageQuery
        if let region = currentRegion {
            request.region = region
        }
        execute(request: request, category: category, selectFirst: selectFirst, onDone: completion)
    }

    private func execute(
        request: MKLocalSearch.Request,
        category: MapQuickCategory?,
        selectFirst: Bool,
        onDone: (() -> Void)?
    ) {
        searchGeneration &+= 1
        let generation = searchGeneration
        activeSearch?.cancel()
        isSearching = true
        errorMessage = nil

        let search = MKLocalSearch(request: request)
        activeSearch = search
        search.start { [weak self] response, error in
            Task { @MainActor in
                guard let self, self.searchGeneration == generation else { return }
                self.isSearching = false
                if let error {
                    self.errorMessage = error.localizedDescription
                    self.results = []
                    onDone?()
                    return
                }
                let mapped = (response?.mapItems ?? []).map { MapPlaceResult(mapItem: $0, category: category) }
                self.results = mapped
                if selectFirst {
                    self.selectedPlace = mapped.first
                }
                if mapped.isEmpty {
                    self.errorMessage = "Không tìm thấy địa điểm phù hợp trong khu vực này."
                }
                onDone?()
            }
        }
    }

    private func addHistory(
        query: String,
        subtitle: String = "",
        latitude: Double? = nil,
        longitude: Double? = nil,
        searchType: String? = nil
    ) {
        history.removeAll { $0.query.caseInsensitiveCompare(query) == .orderedSame }
        history.insert(
            SearchHistoryEntry(
                query: query,
                subtitle: subtitle,
                latitude: latitude,
                longitude: longitude,
                searchType: searchType
            ),
            at: 0
        )
        if history.count > Self.maxHistory {
            history = Array(history.prefix(Self.maxHistory))
        }
        saveHistory()
    }

    private func loadPersistence() {
        let defaults = UserDefaults.standard
        if let data = defaults.data(forKey: Self.historyKey),
           let decoded = try? JSONDecoder().decode([SearchHistoryEntry].self, from: data) {
            history = decoded
        }
        if let data = defaults.data(forKey: Self.savedKey),
           let decoded = try? JSONDecoder().decode([StoredPlace].self, from: data) {
            savedPlaces = decoded
        }
    }

    private func saveHistory() {
        if let encoded = try? JSONEncoder().encode(history) {
            UserDefaults.standard.set(encoded, forKey: Self.historyKey)
        }
    }

    private func savePlaces() {
        if let encoded = try? JSONEncoder().encode(savedPlaces) {
            UserDefaults.standard.set(encoded, forKey: Self.savedKey)
        }
    }
}

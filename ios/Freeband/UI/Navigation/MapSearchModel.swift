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
    case shopping
    case cafe
    case hotel
    case gasStation
    case parking
    case hospital

    var id: String { rawValue }

    var title: String {
        switch self {
        case .restaurant: return "Nhà hàng"
        case .shopping: return "Mua sắm"
        case .cafe: return "Quán cà phê"
        case .hotel: return "Khách sạn"
        case .gasStation: return "Trạm xăng"
        case .parking: return "Bãi đỗ xe"
        case .hospital: return "Bệnh viện"
        }
    }

    var systemImage: String {
        switch self {
        case .restaurant: return "fork.knife"
        case .shopping: return "bag.fill"
        case .cafe: return "cup.and.saucer.fill"
        case .hotel: return "bed.double.fill"
        case .gasStation: return "fuelpump.fill"
        case .parking: return "parkingsign.circle.fill"
        case .hospital: return "cross.case.fill"
        }
    }

    var searchQuery: String {
        switch self {
        case .restaurant: return "Nhà hàng"
        case .shopping: return "Trung tâm mua sắm"
        case .cafe: return "Quán cà phê"
        case .hotel: return "Khách sạn"
        case .gasStation: return "Trạm xăng"
        case .parking: return "Bãi đỗ xe"
        case .hospital: return "Bệnh viện"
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

    init(id: String = UUID().uuidString, query: String, subtitle: String = "", timestamp: Date = Date()) {
        self.id = id
        self.query = query
        self.subtitle = subtitle
        self.timestamp = timestamp
    }
}

struct MapPlaceResult: Identifiable, Hashable {
    let id: String
    let name: String
    let subtitle: String
    let coordinate: CLLocationCoordinate2D
    let category: MapQuickCategory?

    var asStoredPlace: StoredPlace {
        StoredPlace(id: id, name: name, subtitle: subtitle, latitude: coordinate.latitude, longitude: coordinate.longitude)
    }

    init(mapItem: MKMapItem, category: MapQuickCategory? = nil) {
        let coord = mapItem.placemark.coordinate
        let title = mapItem.name ?? mapItem.placemark.title ?? "Địa điểm"
        let detail = mapItem.placemark.title ?? ""
        self.id = "\(title)-\(String(format: "%.5f", coord.latitude))-\(String(format: "%.5f", coord.longitude))"
        self.name = title
        self.subtitle = detail
        self.coordinate = coord
        self.category = category
    }

    init(stored: StoredPlace) {
        self.id = stored.id
        self.name = stored.name
        self.subtitle = stored.subtitle
        self.coordinate = stored.coordinate
        self.category = nil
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

    var currentRegion: MKCoordinateRegion? {
        didSet {
            if let region = currentRegion {
                completer.region = region
            }
        }
    }

    private let completer = MKLocalSearchCompleter()
    private var activeSearch: MKLocalSearch?

    private static let historyKey = "freeband.map.searchHistory"
    private static let savedKey = "freeband.map.savedPlaces"
    private static let maxHistory = 15

    override init() {
        super.init()
        completer.delegate = self
        completer.resultTypes = [.address, .pointOfInterest]
        loadPersistence()
    }

    func updateCompleter(for text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        errorMessage = nil
        if trimmed.isEmpty {
            completions = []
            completer.queryFragment = ""
        } else {
            completer.queryFragment = trimmed
        }
    }

    func search(query: String, completion: (() -> Void)? = nil) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        selectedCategory = nil
        addHistory(query: trimmed)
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

    func toggleCategory(_ category: MapQuickCategory, onRegionReady: @escaping (MapPlaceResult?) -> Void) {
        if selectedCategory == category {
            clearSearch()
            onRegionReady(nil)
            return
        }
        selectedCategory = category
        selectedPlace = nil
        runLocalSearch(naturalLanguageQuery: category.searchQuery, category: category, selectFirst: false) { [weak self] in
            onRegionReady(self?.results.first)
        }
    }

    func selectStoredPlace(_ place: StoredPlace) {
        let result = MapPlaceResult(stored: place)
        selectedCategory = nil
        results = [result]
        selectedPlace = result
        addHistory(query: place.name, subtitle: place.subtitle)
    }

    func clearSearch() {
        activeSearch?.cancel()
        activeSearch = nil
        selectedCategory = nil
        selectedPlace = nil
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
            self.completions = items
        }
    }

    nonisolated func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: Error) {
        Task { @MainActor in
            self.completions = []
        }
    }

    // MARK: - Private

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
        activeSearch?.cancel()
        isSearching = true
        errorMessage = nil

        let search = MKLocalSearch(request: request)
        activeSearch = search
        search.start { [weak self] response, error in
            Task { @MainActor in
                guard let self else { return }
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

    private func addHistory(query: String, subtitle: String = "") {
        history.removeAll { $0.query.caseInsensitiveCompare(query) == .orderedSame }
        history.insert(SearchHistoryEntry(query: query, subtitle: subtitle), at: 0)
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

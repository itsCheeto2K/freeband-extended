import CoreLocation
import MapKit
import SwiftUI
import UIKit

/// Live Apple Maps view centered on the user's GPS position with a floating Google Maps-inspired search UI.
struct NavigationMapView: View {
    @EnvironmentObject private var router: AppRouter
    @StateObject private var location = NavigationLocationManager()
    @StateObject private var searchModel = MapSearchModel()
    @StateObject private var preferences = MapPreferences()

    @State private var position: MapCameraPosition = .userLocation(fallback: .automatic)
    @State private var isSearchPresented = false
    @State private var searchFromVoice = false
    @State private var isNavigating = false
    @State private var isLayersPresented = false
    @State private var isSavedPlacesPresented = false
    @State private var currentCamera: MapCamera?
    @State private var cameraHeading: Double = 0
    @State private var lookAroundScene: MKLookAroundScene?
    @State private var isLookAroundPresented = false
    @State private var isLookAroundLoading = false
    @State private var lookAroundMessage: String?

    private let overlayAnimation = Animation.easeInOut(duration: 0.25)

    var body: some View {
        ZStack(alignment: .top) {
            // Map always renders behind the entire search area
            Map(position: $position, selection: $searchModel.selectedPlace) {
                UserAnnotation()
                ForEach(searchModel.results) { place in
                    Marker(
                        place.name,
                        systemImage: place.category?.systemImage ?? "mappin",
                        coordinate: place.coordinate
                    )
                    .tint(MapSearchTheme.accent)
                    .tag(place)
                }
            }
            .mapStyle(preferences.mapStyle)
            .mapControls {
                MapScaleView()
            }
            .onMapCameraChange(frequency: .continuous) { context in
                currentCamera = context.camera
                cameraHeading = context.camera.heading
            }
            .onMapCameraChange(frequency: .onEnd) { context in
                searchModel.currentRegion = context.region
                currentCamera = context.camera
                cameraHeading = context.camera.heading
            }
            .ignoresSafeArea(edges: .top)

            // Two right-edge floating control groups matching the prototype:
            // Top: Map Layers + Compass | Bottom: Saved Places + Recenter GPS
            if !isSearchPresented {
                MapControlsOverlay(
                    topOffset: isNavigating ? 78 : 114,
                    bottomOffset: (!isNavigating && searchModel.selectedPlace != nil) ? 148 : 16,
                    cameraHeading: cameraHeading,
                    showTopGroup: true,
                    showBottomGroup: true,
                    showLayers: !isNavigating,
                    onTapLayers: {
                        lookAroundMessage = nil
                        isLayersPresented = true
                    },
                    onTapCompass: resetCompassHeading,
                    onTapSaved: { isSavedPlacesPresented = true },
                    onTapRecenter: recenterOnUser
                )
                .transition(.opacity)
            }

            // Floating Search Bar + Quick Category Chips (hidden while navigating or when SearchOverlay is open)
            if !isNavigating && !isSearchPresented {
                VStack(alignment: .leading, spacing: 8) {
                    FloatingSearchBar(
                        onTapSearch: { openSearch(voice: false) },
                        onTapMic: { openSearch(voice: true) },
                        onTapAvatar: { router.tab = .band }
                    )

                    QuickCategoryBar(selectedCategory: searchModel.selectedCategory) { category in
                        searchModel.toggleCategory(category) { first in
                            if let first {
                                focusCamera(on: first.coordinate, spanDelta: 0.03)
                            }
                        }
                    }

                    if searchModel.isSearching {
                        ProgressView()
                            .tint(MapSearchTheme.accent)
                            .padding(.horizontal, 18)
                    } else if let errorMessage = searchModel.errorMessage {
                        statusChip(errorMessage)
                            .padding(.horizontal, 14)
                    }

                    if location.isDenied {
                        permissionBanner
                            .padding(.horizontal, 14)
                    }
                }
                .padding(.top, 8)
                .transition(.move(edge: .top).combined(with: .opacity))
            }

            // Minimal active navigation header while navigating
            if isNavigating, let destination = searchModel.selectedPlace {
                activeNavigationPanel(destination: destination)
                    .padding(.horizontal, 14)
                    .padding(.top, 8)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }

            // Bottom selected place card
            if !isNavigating && !isSearchPresented, let place = searchModel.selectedPlace {
                VStack {
                    Spacer()
                    selectedPlaceCard(place)
                        .padding(.horizontal, 14)
                        .padding(.bottom, 12)
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            // Full-screen search overlay
            if isSearchPresented {
                SearchOverlay(
                    searchModel: searchModel,
                    focusOnVoice: searchFromVoice,
                    onClose: {
                        withAnimation(overlayAnimation) {
                            isSearchPresented = false
                            searchFromVoice = false
                        }
                    },
                    onSelectResult: { place in
                        if let place {
                            focusCamera(on: place.coordinate, spanDelta: 0.012)
                        }
                    }
                )
                .transition(.opacity)
            }
        }
        .animation(overlayAnimation, value: isSearchPresented)
        .animation(overlayAnimation, value: isNavigating)
        .animation(overlayAnimation, value: searchModel.selectedPlace)
        .sheet(isPresented: $isLayersPresented) {
            MapLayersSheet(
                preferences: preferences,
                isLookAroundLoading: isLookAroundLoading,
                lookAroundMessage: lookAroundMessage,
                onTapLookAround: requestLookAround,
                onClose: { isLayersPresented = false }
            )
        }
        .sheet(isPresented: $isSavedPlacesPresented) {
            SavedPlacesSheet(
                searchModel: searchModel,
                userLocation: location.lastLocation,
                onSelectPlace: { place in
                    isSavedPlacesPresented = false
                    searchModel.selectStoredPlace(place)
                    focusCamera(on: place.coordinate, spanDelta: 0.012)
                },
                onNavigateToPlace: { place in
                    isSavedPlacesPresented = false
                    searchModel.selectStoredPlace(place)
                    withAnimation(overlayAnimation) {
                        isNavigating = true
                    }
                    focusCamera(on: place.coordinate, spanDelta: 0.008)
                },
                onClose: { isSavedPlacesPresented = false }
            )
        }
        .lookAroundViewer(isPresented: $isLookAroundPresented, initialScene: lookAroundScene)
        .onAppear {
            location.start()
        }
        .onDisappear {
            location.stop()
        }
    }

    // MARK: - Subviews

    private func selectedPlaceCard(_ place: MapPlaceResult) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(place.name)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(MapSearchTheme.chipText)
                        .lineLimit(2)
                    if !place.subtitle.isEmpty {
                        Text(place.subtitle)
                            .font(.system(size: 13.5))
                            .foregroundStyle(MapSearchTheme.secondaryText)
                            .lineLimit(2)
                    }
                }
                Spacer(minLength: 4)
                Button {
                    searchModel.toggleSaved(place)
                } label: {
                    Image(systemName: searchModel.isSaved(place) ? "bookmark.fill" : "bookmark")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(searchModel.isSaved(place) ? MapSearchTheme.accent : MapSearchTheme.secondaryText)
                        .frame(width: 34, height: 34)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(searchModel.isSaved(place) ? "Bỏ lưu" : "Lưu địa điểm"))

                Button {
                    searchModel.selectedPlace = nil
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(MapSearchTheme.secondaryText)
                        .frame(width: 34, height: 34)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Đóng"))
            }

            HStack(spacing: 10) {
                Button {
                    withAnimation(overlayAnimation) {
                        isNavigating = true
                    }
                    focusCamera(on: place.coordinate, spanDelta: 0.008)
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.triangle.turn.up.right.diamond.fill")
                            .font(.system(size: 14, weight: .semibold))
                        Text("Bắt đầu")
                            .font(.system(size: 15, weight: .semibold))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 18)
                    .frame(height: 38)
                    .background(Capsule(style: .continuous).fill(MapSearchTheme.accent))
                }
                .buttonStyle(.plain)

                if searchModel.selectedCategory != nil {
                    Button {
                        searchModel.clearSearch()
                    } label: {
                        Text("Xóa bộ lọc")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(MapSearchTheme.chipText)
                            .padding(.horizontal, 14)
                            .frame(height: 38)
                            .background(Capsule(style: .continuous).fill(MapSearchTheme.divider))
                    }
                    .buttonStyle(.plain)
                }

                Spacer()
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(MapSearchTheme.surface)
                .shadow(color: MapSearchTheme.shadow, radius: 12, x: 0, y: 4)
        )
    }

    private func activeNavigationPanel(destination: MapPlaceResult) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "arrow.triangle.turn.up.right.circle.fill")
                .font(.system(size: 26))
                .foregroundStyle(MapSearchTheme.accent)
            VStack(alignment: .leading, spacing: 2) {
                Text("Đang điều hướng")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(MapSearchTheme.secondaryText)
                Text(destination.name)
                    .font(.system(size: 15.5, weight: .semibold))
                    .foregroundStyle(MapSearchTheme.chipText)
                    .lineLimit(1)
            }
            Spacer()
            Button {
                withAnimation(overlayAnimation) {
                    isNavigating = false
                }
            } label: {
                Text("Dừng")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .frame(height: 34)
                    .background(Capsule(style: .continuous).fill(Color.red.opacity(0.85)))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(MapSearchTheme.surface)
                .shadow(color: MapSearchTheme.shadow, radius: 10, x: 0, y: 3)
        )
    }

    private func statusChip(_ text: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "info.circle.fill")
                .font(.system(size: 13))
                .foregroundStyle(MapSearchTheme.accent)
            Text(text)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(MapSearchTheme.chipText)
                .lineLimit(2)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(
            Capsule(style: .continuous)
                .fill(MapSearchTheme.surface)
                .shadow(color: MapSearchTheme.shadow, radius: 6, x: 0, y: 2)
        )
    }

    private var permissionBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "location.slash.fill")
                .foregroundStyle(.low)
                .accessibilityHidden(true)
            Text("Quyền vị trí đang tắt. Mở Cài đặt để hiện chấm xanh GPS.")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(MapSearchTheme.chipText)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            Button("Cài đặt") {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            }
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(MapSearchTheme.accent)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(MapSearchTheme.surface)
                .shadow(color: MapSearchTheme.shadow, radius: 6, x: 0, y: 2)
        )
    }

    // MARK: - Helpers

    private func openSearch(voice: Bool) {
        searchFromVoice = voice
        withAnimation(overlayAnimation) {
            isSearchPresented = true
        }
    }

    private func focusCamera(on coordinate: CLLocationCoordinate2D, spanDelta: CLLocationDegrees) {
        withAnimation(overlayAnimation) {
            position = .region(
                MKCoordinateRegion(
                    center: coordinate,
                    span: MKCoordinateSpan(latitudeDelta: spanDelta, longitudeDelta: spanDelta)
                )
            )
        }
    }

    private func recenterOnUser() {
        withAnimation(overlayAnimation) {
            position = .userLocation(fallback: .automatic)
        }
    }

    private func resetCompassHeading() {
        guard let camera = currentCamera else { return }
        var northUp = camera
        northUp.heading = 0
        withAnimation(overlayAnimation) {
            position = .camera(northUp)
        }
    }

    private func requestLookAround() {
        let coordinate = searchModel.selectedPlace?.coordinate ?? searchModel.currentRegion?.center
        guard let coordinate else {
            lookAroundMessage = "Di chuyển bản đồ tới một khu vực để thử Xem phố."
            return
        }
        isLookAroundLoading = true
        lookAroundMessage = nil
        Task {
            let request = MKLookAroundSceneRequest(coordinate: coordinate)
            do {
                if let scene = try await request.scene {
                    isLookAroundLoading = false
                    lookAroundScene = scene
                    isLayersPresented = false
                    isLookAroundPresented = true
                } else {
                    isLookAroundLoading = false
                    lookAroundMessage = "Apple chưa có dữ liệu Xem phố tại khu vực này."
                }
            } catch {
                isLookAroundLoading = false
                lookAroundMessage = "Không thể tải Xem phố tại khu vực này."
            }
        }
    }
}

/// Manages When-In-Use GPS updates for the Navigation map tab.
@MainActor
private final class NavigationLocationManager: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published private(set) var authorizationStatus: CLAuthorizationStatus
    @Published private(set) var lastLocation: CLLocation?

    private let manager = CLLocationManager()
    private var isActive = false

    var isDenied: Bool {
        authorizationStatus == .denied || authorizationStatus == .restricted
    }

    override init() {
        authorizationStatus = manager.authorizationStatus
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
    }

    func start() {
        isActive = true
        authorizationStatus = manager.authorizationStatus
        switch authorizationStatus {
        case .notDetermined:
            manager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse, .authorizedAlways:
            manager.startUpdatingLocation()
        default:
            break
        }
    }

    func stop() {
        isActive = false
        manager.stopUpdatingLocation()
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            self.authorizationStatus = status
            guard self.isActive else { return }
            if status == .authorizedWhenInUse || status == .authorizedAlways {
                self.manager.startUpdatingLocation()
            } else {
                self.manager.stopUpdatingLocation()
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let latest = locations.last else { return }
        Task { @MainActor in
            self.lastLocation = latest
        }
    }
}

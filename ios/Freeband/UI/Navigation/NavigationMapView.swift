import CoreLocation
import MapKit
import SwiftUI
import UIKit

/// Live Apple Maps view with Google Maps-inspired search, category POI search,
/// custom blue location dot + accuracy circle + heading cone, floating map controls,
/// and a non-dimming 3-detent Place Detail Bottom Sheet.
struct NavigationMapView: View {
    @EnvironmentObject private var router: AppRouter
    @StateObject private var location = NavigationLocationManager()
    @StateObject private var searchModel = MapSearchModel()
    @StateObject private var preferences = MapPreferences()
    @StateObject private var placeVM = PlaceDetailViewModel()

    @State private var position: MapCameraPosition = .automatic
    @State private var selectedMapFeature: MapFeature?
    @State private var isSearchPresented = false
    @State private var searchFromVoice = false
    @State private var isNavigating = false
    @State private var isLayersPresented = false
    @State private var isSavedPlacesPresented = false
    @State private var currentCamera: MapCamera?
    @State private var cameraHeading: Double = 0
    @State private var isFollowingUser = true
    @State private var hasCenteredOnUserOnce = false
    @State private var suppressNextPanExit = false

    @State private var lookAroundScene: MKLookAroundScene?
    @State private var isLookAroundPresented = false
    @State private var isLookAroundLoading = false
    @State private var lookAroundMessage: String?

    private let overlayAnimation = Animation.easeInOut(duration: 0.25)
    private static let defaultFollowDistance: CLLocationDistance = 1200

    private var isShowingDetailSheet: Bool {
        placeVM.isPresented && !isNavigating && !isSearchPresented
    }

    var body: some View {
        ZStack(alignment: .top) {
            // Map always renders behind the entire search & sheet UI
            Map(position: $position, selection: $selectedMapFeature) {
                // Real meter-based GPS accuracy circle
                if let userLoc = location.lastLocation,
                   location.locationState == .active || location.locationState == .lowAccuracy {
                    MapCircle(center: userLoc.coordinate, radius: max(userLoc.horizontalAccuracy, 8))
                        .foregroundStyle(Color(hex: 0x4285F4).opacity(location.locationState == .lowAccuracy ? 0.14 : 0.12))
                        .stroke(Color(hex: 0x4285F4).opacity(0.32), lineWidth: 1)
                }

                // Route preview polyline from MKDirections
                if let route = placeVM.routePreview?.route {
                    MapPolyline(route.polyline)
                        .stroke(PlaceDetailTheme.brightTeal, lineWidth: 6)
                }

                // Custom Google Maps-style blue dot + heading cone (no duplicate UserAnnotation)
                if let userLoc = location.lastLocation,
                   location.locationState != .permissionDenied,
                   location.locationState != .unavailable {
                    Annotation("", coordinate: userLoc.coordinate, anchor: .center) {
                        UserLocationMarker(
                            locationState: location.locationState,
                            deviceHeading: location.smoothedHeading,
                            headingAccuracy: location.headingAccuracy,
                            cameraHeading: cameraHeading
                        )
                    }
                    .annotationTitles(.hidden)
                }

                // Search / category / saved POI markers (tap opens PlaceDetailSheet)
                ForEach(searchModel.results) { place in
                    if placeVM.selectedPlace?.id != place.id {
                        Annotation(place.name, coordinate: place.coordinate, anchor: .bottom) {
                            Button {
                                openPlaceDetail(place)
                            } label: {
                                ZStack {
                                    Circle()
                                        .fill(MapSearchTheme.accent)
                                        .frame(width: 28, height: 28)
                                        .overlay(Circle().strokeBorder(Color.white, lineWidth: 2))
                                        .shadow(color: Color.black.opacity(0.3), radius: 3, x: 0, y: 2)
                                    Image(systemName: place.category?.systemImage ?? "mappin")
                                        .font(.system(size: 12, weight: .bold))
                                        .foregroundStyle(.white)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                // Single highlighted red marker for the currently selected place
                if let selected = placeVM.selectedPlace {
                    Annotation(selected.name, coordinate: selected.coordinate, anchor: .bottom) {
                        SelectedPlacePin()
                    }
                }
            }
            .mapStyle(preferences.mapStyle)
            .mapControls {
                MapScaleView()
            }
            .simultaneousGesture(
                DragGesture(minimumDistance: 6).onChanged { _ in
                    if isFollowingUser && !suppressNextPanExit {
                        isFollowingUser = false
                        #if DEBUG
                        print("[CAMERA] followMode=false (user drag)")
                        #endif
                    }
                }
            )
            .onMapCameraChange(frequency: .continuous) { context in
                currentCamera = context.camera
                cameraHeading = context.camera.heading
            }
            .onMapCameraChange(frequency: .onEnd) { context in
                suppressNextPanExit = false
                searchModel.currentRegion = context.region
                currentCamera = context.camera
                cameraHeading = context.camera.heading
                #if DEBUG
                print(String(
                    format: "[CAMERA] center=(%.6f, %.6f) heading=%.1f° dist=%.0fm follow=%@",
                    context.camera.centerCoordinate.latitude,
                    context.camera.centerCoordinate.longitude,
                    context.camera.heading,
                    context.camera.distance,
                    isFollowingUser ? "true" : "false"
                ))
                #endif
            }
            .ignoresSafeArea(edges: .top)

            // Two right-edge floating control groups (temporarily hidden while Place Detail Sheet is open)
            if !isSearchPresented && !isShowingDetailSheet {
                MapControlsOverlay(
                    topOffset: isNavigating ? 78 : 114,
                    bottomOffset: 16,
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

            // Floating Search Bar + Quick Category Chips
            if !isNavigating && !isSearchPresented && !(isShowingDetailSheet && placeVM.sheetDetent == .expanded) {
                VStack(alignment: .leading, spacing: 8) {
                    FloatingSearchBar(
                        onTapSearch: { openSearch(voice: false) },
                        onTapMic: { openSearch(voice: true) },
                        onTapAvatar: { router.tab = .band }
                    )

                    if !isShowingDetailSheet {
                        QuickCategoryBar(selectedCategory: searchModel.selectedCategory) { category in
                            searchModel.toggleCategory(
                                category,
                                userLocation: location.lastLocation,
                                isFollowingUser: isFollowingUser
                            )
                        }

                        if searchModel.showSearchThisArea {
                            HStack {
                                Spacer()
                                searchThisAreaButton
                                Spacer()
                            }
                            .transition(.opacity.combined(with: .move(edge: .top)))
                        }

                        if searchModel.isSearching {
                            ProgressView()
                                .tint(MapSearchTheme.accent)
                                .padding(.horizontal, 18)
                        } else if let errorMessage = searchModel.errorMessage {
                            statusChip(errorMessage)
                                .padding(.horizontal, 14)
                        }

                        if location.locationState == .permissionDenied {
                            permissionBanner("Quyền vị trí đang tắt. Mở Cài đặt để hiện vị trí GPS.")
                                .padding(.horizontal, 14)
                        } else if location.locationState == .acquiring {
                            statusChip("Đang xác định vị trí GPS...")
                                .padding(.horizontal, 14)
                        } else if location.isReducedAccuracy {
                            permissionBanner("Vị trí chính xác đang tắt. Bật trong Cài đặt để định vị tốt hơn.")
                                .padding(.horizontal, 14)
                        }
                    }
                }
                .padding(.top, 8)
                .transition(.move(edge: .top).combined(with: .opacity))
            }

            // Small Look Around thumbnail on map when selected place has a Look Around scene
            if isShowingDetailSheet,
               placeVM.sheetDetent != .expanded,
               let scene = placeVM.lookAroundScene {
                VStack {
                    HStack {
                        Button {
                            lookAroundScene = scene
                            isLookAroundPresented = true
                        } label: {
                            LookAroundPreview(initialScene: scene)
                                .frame(width: 82, height: 58)
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .strokeBorder(Color.white.opacity(0.85), lineWidth: 1.5)
                                )
                                .shadow(color: Color.black.opacity(0.35), radius: 6, x: 0, y: 2)
                        }
                        .buttonStyle(.plain)
                        .padding(.leading, 14)
                        .padding(.top, 70)
                        Spacer()
                    }
                    Spacer()
                }
                .transition(.opacity)
            }

            // Minimal active navigation header while navigating
            if isNavigating, let destination = placeVM.selectedPlace ?? searchModel.selectedPlace {
                activeNavigationPanel(destination: destination)
                    .padding(.horizontal, 14)
                    .padding(.top, 8)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }

            // Non-dimming 3-detent Place Detail Bottom Sheet
            if isShowingDetailSheet, let selected = placeVM.selectedPlace {
                PlaceDetailSheet(
                    viewModel: placeVM,
                    isSaved: searchModel.isSaved(selected),
                    userLocation: location.lastLocation,
                    onToggleSave: {
                        searchModel.toggleSaved(selected)
                    },
                    onStartNavigation: {
                        withAnimation(overlayAnimation) {
                            isNavigating = true
                            router.hidesTabBar = false
                        }
                        focusCamera(on: selected.coordinate, distance: 800, offsetForSheet: false)
                    },
                    onOpenLookAround: {
                        if let scene = placeVM.lookAroundScene {
                            lookAroundScene = scene
                            isLookAroundPresented = true
                        }
                    },
                    onClose: closePlaceDetail
                )
                .transition(.move(edge: .bottom))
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
                            openPlaceDetail(place)
                        }
                    }
                )
                .transition(.opacity)
            }
        }
        .animation(overlayAnimation, value: isSearchPresented)
        .animation(overlayAnimation, value: isNavigating)
        .animation(overlayAnimation, value: placeVM.selectedPlace)
        .animation(overlayAnimation, value: searchModel.showSearchThisArea)
        .onChange(of: selectedMapFeature) { _, feature in
            guard let feature else { return }
            isFollowingUser = false
            searchModel.selectedPlace = nil
            placeVM.select(mapFeature: feature, userLocation: location.lastLocation)
            router.hidesTabBar = true
            focusCamera(on: feature.coordinate, distance: 1100, offsetForSheet: true)
        }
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
                    let result = MapPlaceResult(stored: place)
                    searchModel.selectStoredPlace(place)
                    openPlaceDetail(result)
                },
                onNavigateToPlace: { place in
                    isSavedPlacesPresented = false
                    let result = MapPlaceResult(stored: place)
                    searchModel.selectStoredPlace(place)
                    placeVM.select(place: result)
                    isFollowingUser = false
                    withAnimation(overlayAnimation) {
                        isNavigating = true
                        router.hidesTabBar = false
                    }
                    focusCamera(on: result.coordinate, distance: 800, offsetForSheet: false)
                },
                onClose: { isSavedPlacesPresented = false }
            )
        }
        .lookAroundViewer(isPresented: $isLookAroundPresented, initialScene: lookAroundScene)
        .onChange(of: location.lastLocation) { _, newLocation in
            guard let newLocation else { return }
            if !hasCenteredOnUserOnce {
                hasCenteredOnUserOnce = true
                moveCameraToUser(newLocation, distance: Self.defaultFollowDistance)
            } else if isFollowingUser && !isShowingDetailSheet {
                moveCameraToUser(newLocation, distance: currentCamera?.distance ?? Self.defaultFollowDistance)
            }
        }
        .onAppear {
            location.start()
        }
        .onDisappear {
            location.stop()
            router.hidesTabBar = false
        }
    }

    // MARK: - Subviews

    private var searchThisAreaButton: some View {
        Button {
            searchModel.searchCategoryInCurrentArea(userLocation: location.lastLocation)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 13, weight: .semibold))
                Text("Tìm kiếm khu vực này")
                    .font(.system(size: 13.5, weight: .semibold))
            }
            .foregroundStyle(MapSearchTheme.chipText)
            .padding(.horizontal, 14)
            .frame(height: 36)
            .background(
                Capsule(style: .continuous)
                    .fill(MapSearchTheme.surface)
                    .shadow(color: MapSearchTheme.shadow, radius: 8, x: 0, y: 2)
            )
        }
        .buttonStyle(.plain)
    }

    private func activeNavigationPanel(destination: MapPlaceResult) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "arrow.triangle.turn.up.right.circle.fill")
                .font(.system(size: 26))
                .foregroundStyle(PlaceDetailTheme.brightTeal)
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
                    if placeVM.isPresented {
                        router.hidesTabBar = true
                    }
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

    private func permissionBanner(_ message: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "location.slash.fill")
                .foregroundStyle(.low)
                .accessibilityHidden(true)
            Text(message)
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

    // MARK: - Actions & Camera

    private func openSearch(voice: Bool) {
        searchFromVoice = voice
        withAnimation(overlayAnimation) {
            isSearchPresented = true
        }
    }

    private func openPlaceDetail(_ place: MapPlaceResult) {
        isFollowingUser = false
        selectedMapFeature = nil
        searchModel.selectedPlace = place
        placeVM.select(place: place)
        withAnimation(overlayAnimation) {
            router.hidesTabBar = true
        }
        focusCamera(on: place.coordinate, distance: 1100, offsetForSheet: true)
    }

    private func closePlaceDetail() {
        withAnimation(overlayAnimation) {
            selectedMapFeature = nil
            searchModel.selectedPlace = nil
            placeVM.clear()
            router.hidesTabBar = false
        }
    }

    private func focusCamera(on coordinate: CLLocationCoordinate2D, distance: CLLocationDistance, offsetForSheet: Bool) {
        suppressNextPanExit = true
        // Slightly shift center south so the pin stays visible above the Medium Bottom Sheet
        let adjustedLat = offsetForSheet ? coordinate.latitude - 0.0018 : coordinate.latitude
        let camera = MapCamera(
            centerCoordinate: CLLocationCoordinate2D(latitude: adjustedLat, longitude: coordinate.longitude),
            distance: distance,
            heading: currentCamera?.heading ?? 0,
            pitch: currentCamera?.pitch ?? 0
        )
        withAnimation(overlayAnimation) {
            position = .camera(camera)
        }
    }

    private func moveCameraToUser(_ userLocation: CLLocation, distance: CLLocationDistance) {
        suppressNextPanExit = true
        let camera = MapCamera(
            centerCoordinate: userLocation.coordinate,
            distance: distance,
            heading: currentCamera?.heading ?? 0,
            pitch: currentCamera?.pitch ?? 0
        )
        withAnimation(overlayAnimation) {
            position = .camera(camera)
        }
    }

    private func recenterOnUser() {
        guard let userLocation = location.lastLocation else {
            location.start()
            return
        }
        isFollowingUser = true
        moveCameraToUser(userLocation, distance: Self.defaultFollowDistance)
        #if DEBUG
        print("[CAMERA] followMode=true (recenter)")
        #endif
    }

    private func resetCompassHeading() {
        guard let camera = currentCamera else { return }
        suppressNextPanExit = true
        var northUp = camera
        northUp.heading = 0
        withAnimation(overlayAnimation) {
            position = .camera(northUp)
        }
    }

    private func requestLookAround() {
        let coordinate = placeVM.selectedPlace?.coordinate
            ?? searchModel.selectedPlace?.coordinate
            ?? location.lastLocation?.coordinate
            ?? searchModel.currentRegion?.center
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

/// Red teardrop marker highlighting the single currently selected place (`#EF4444` / `#862525`).
private struct SelectedPlacePin: View {
    var body: some View {
        ZStack {
            Image(systemName: "drop.fill")
                .font(.system(size: 36, weight: .bold))
                .foregroundStyle(PlaceDetailTheme.selectedPinRed)
                .rotationEffect(.degrees(180))
                .shadow(color: Color.black.opacity(0.35), radius: 5, x: 0, y: 3)
            Circle()
                .fill(PlaceDetailTheme.selectedPinInner)
                .frame(width: 11, height: 11)
                .offset(y: -5)
        }
        .frame(width: 40, height: 42)
        .accessibilityHidden(true)
    }
}

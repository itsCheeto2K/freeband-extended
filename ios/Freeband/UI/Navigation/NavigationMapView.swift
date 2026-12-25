import CoreLocation
import MapKit
import SwiftData
import SwiftUI
import UIKit

/// Single unified Map view supporting Exploring, Place Detail, Route Preview,
/// Calculating Route, Active Navigation, and Arrived modes without recreating the Map.
struct NavigationMapView: View {
    @EnvironmentObject private var router: AppRouter
    @EnvironmentObject private var model: AppModel
    @Environment(\.scenePhase) private var scenePhase
    @Query(sort: \Band.addedAt) private var bands: [Band]
    @AppStorage("selectedBand") private var selectedBand = ""

    @StateObject private var location = NavigationLocationManager()
    @StateObject private var searchModel = MapSearchModel()
    @StateObject private var preferences = MapPreferences()
    @StateObject private var placeVM = PlaceDetailViewModel()
    @StateObject private var nav = NavigationCoordinator()
    @StateObject private var simulator = NavigationRouteSimulator()

    @State private var position: MapCameraPosition = .automatic
    @State private var selectedMapFeature: MapFeature?
    private enum RouteSearchTarget {
        case origin
        case destination
    }

    @State private var isSearchPresented = false
    @State private var isSearchCoverPresented = false
    @State private var searchFromVoice = false
    @State private var routeSearchTarget: RouteSearchTarget?
    @State private var showsOriginMismatchAlert = false
    @State private var endpointPanelHeight: CGFloat = 86
    @State private var isLayersPresented = false
    @State private var isSavedPlacesPresented = false
    @State private var currentCamera: MapCamera?
    @State private var cameraHeading: Double = 0
    @State private var mapViewportSize: CGSize = CGSize(width: 414, height: 896)
    @State private var mapSafeAreaInsets: EdgeInsets = EdgeInsets(top: 48, leading: 0, bottom: 34, trailing: 0)
    @State private var isFollowingUser = true
    @State private var hasCenteredOnUserOnce = false
    @State private var suppressNextPanExit = false

    @State private var lookAroundScene: MKLookAroundScene?
    @State private var isLookAroundPresented = false
    @State private var isLookAroundLoading = false
    @State private var lookAroundMessage: String?
    @State private var pendingImportConfirmation: ExternalLocationImport?
    @State private var importNoticeMessage: String?

    private let overlayAnimation = Animation.easeInOut(duration: 0.25)
    private static let defaultFollowDistance: CLLocationDistance = 1200

    private var activeBand: Band? {
        bands.first { $0.id.uuidString == selectedBand } ?? bands.first
    }

    private var isInFullScreenFlow: Bool {
        nav.mode != .exploring
    }

    var body: some View {
        ZStack(alignment: .top) {
            // Single persistent Map instance across all navigation modes wrapped in MapReader for Long Press Dropped Pin
            MapReader { proxy in
            Map(position: $position, selection: $selectedMapFeature) {
                // Real meter-based GPS accuracy circle
                if let userLoc = location.lastLocation,
                   location.locationState == .active || location.locationState == .lowAccuracy {
                    MapCircle(center: userLoc.coordinate, radius: max(userLoc.horizontalAccuracy, 8))
                        .foregroundStyle(Color(hex: 0x4285F4).opacity(location.locationState == .lowAccuracy ? 0.14 : 0.12))
                        .stroke(Color(hex: 0x4285F4).opacity(0.32), lineWidth: 1)
                }

                // Route Preview polylines (stable RouteOption ID; selected rendered once, alternates separate)
                if nav.mode == .routePreview {
                    ForEach(nav.alternativeRouteOptions) { option in
                        MapPolyline(option.route.polyline)
                            .stroke(Color(hex: 0x2C5F8A).opacity(0.55), lineWidth: 5)
                    }
                    if let selected = nav.selectedRouteOption {
                        MapPolyline(selected.route.polyline)
                            .stroke(PlaceDetailTheme.brightTeal, lineWidth: 7)
                    }
                    // Collision-checked ETA labels (selected route always wins; overlapping alternate label is hidden)
                    ForEach(nav.computeETALabelPlacements(visibleSpan: searchModel.currentRegion?.span)) { placement in
                        Annotation("", coordinate: placement.coordinate, anchor: .center) {
                            RouteETALabel(
                                durationText: NavigationCoordinator.formatDuration(placement.option.route.expectedTravelTime),
                                isSelected: placement.isSelected
                            ) {
                                withAnimation(overlayAnimation) {
                                    nav.selectRoute(id: placement.option.id)
                                }
                            }
                        }
                        .annotationTitles(.hidden)
                    }
                }

                // Active Navigation polyline
                if (nav.mode == .activeNavigation || nav.mode == .arrived), let route = nav.activeRoute {
                    MapPolyline(route.polyline)
                        .stroke(PlaceDetailTheme.brightTeal, lineWidth: 7)
                }

                // Custom Google Maps-style blue dot + heading cone (route-matched in active navigation when confident)
                if let userLoc = (nav.mode == .activeNavigation && simulator.isRunning ? simulator.lastSimulatedLocation : nil) ?? location.lastLocation,
                   location.locationState != .permissionDenied,
                   location.locationState != .unavailable {
                    let markerCoord = (nav.mode == .activeNavigation ? nav.displayedUserCoordinate : nil) ?? userLoc.coordinate
                    Annotation("", coordinate: markerCoord, anchor: .center) {
                        UserLocationMarker(
                            locationState: location.locationState,
                            headingManager: location.headingManager
                        )
                    }
                    .annotationTitles(.hidden)
                }

                // Search / category / saved POI markers (exploring & placeDetail only)
                if nav.mode == .exploring || nav.mode == .placeDetail {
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
                }

                // Single highlighted red destination marker
                if let dest = (nav.mode == .routePreview || nav.mode == .activeNavigation || nav.mode == .arrived)
                    ? nav.destination
                    : placeVM.selectedPlace {
                    Annotation(dest.name, coordinate: dest.coordinate, anchor: .bottom) {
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
                    }
                }
            )
            .onMapCameraChange(frequency: .continuous) { context in
                // Forward heading directly to UIKit CADisplayLink without rebuilding NavigationMapView.body
                location.headingManager.setCameraHeading(context.camera.heading)
            }
            .onMapCameraChange(frequency: .onEnd) { context in
                suppressNextPanExit = false
                searchModel.currentRegion = context.region
                currentCamera = context.camera
                cameraHeading = context.camera.heading
                location.headingManager.setCameraHeading(context.camera.heading)
            }
            .background(
                GeometryReader { geo in
                    Color.clear
                        .onAppear {
                            mapViewportSize = geo.size
                            mapSafeAreaInsets = geo.safeAreaInsets
                        }
                        .onChange(of: geo.size) { _, newSize in
                            mapViewportSize = newSize
                            mapSafeAreaInsets = geo.safeAreaInsets
                        }
                }
            )
            .simultaneousGesture(
                LongPressGesture(minimumDuration: 0.55)
                    .sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .local))
                    .onEnded { value in
                        guard nav.mode == .exploring || nav.mode == .placeDetail else { return }
                        if case .second(true, let drag?) = value,
                           let coordinate = proxy.convert(drag.location, from: .local) {
                            dropPin(at: coordinate)
                        }
                    }
            )
            .onTapGesture { point in
                guard nav.mode == .routePreview,
                      let coordinate = proxy.convert(point, from: .local) else {
                    return
                }
                withAnimation(overlayAnimation) {
                    nav.selectNearestRoute(to: coordinate, visibleSpan: searchModel.currentRegion?.span)
                }
            }
            .ignoresSafeArea(edges: .top)
            } // MapReader

            // EXPLORING MODE UI
            if nav.mode == .exploring && !isSearchPresented {
                MapControlsOverlay(
                    topOffset: 114,
                    bottomOffset: 16,
                    cameraHeading: cameraHeading,
                    showTopGroup: true,
                    showBottomGroup: true,
                    showLayers: true,
                    onTapLayers: {
                        lookAroundMessage = nil
                        isLayersPresented = true
                    },
                    onTapCompass: resetCompassHeading,
                    onTapSaved: { isSavedPlacesPresented = true },
                    onTapRecenter: recenterOnUser
                )
                .transition(.opacity)

                VStack(alignment: .leading, spacing: 8) {
                    FloatingSearchBar(
                        onTapSearch: { openSearch(voice: false) },
                        onTapMic: { openSearch(voice: true) },
                        onTapAvatar: { router.tab = .band }
                    )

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
                .padding(.top, 8)
                .transition(.move(edge: .top).combined(with: .opacity))
            }

            // PLACE DETAIL MODE UI (Search Bar + Look Around pill; sheet itself is native .sheet below)
            if nav.mode == .placeDetail, let _ = placeVM.selectedPlace {
                if placeVM.sheetDetent != .expanded && !isSearchPresented {
                    VStack(spacing: 8) {
                        FloatingSearchBar(
                            onTapSearch: { openSearch(voice: false) },
                            onTapMic: { openSearch(voice: true) },
                            onTapAvatar: { router.tab = .band }
                        )
                        if let navErr = nav.routeError {
                            statusChip(navErr)
                                .padding(.horizontal, 14)
                        }
                    }
                    .padding(.top, 8)
                    .transition(.opacity)
                }

                if placeVM.sheetDetent != .expanded, let scene = placeVM.lookAroundScene {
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
            }

            // CALCULATING ROUTE (Direct Start Flow B loading state)
            if nav.mode == .calculatingRoute {
                ZStack {
                    Color.black.opacity(0.25).ignoresSafeArea()
                    HStack(spacing: 12) {
                        ProgressView()
                            .tint(PlaceDetailTheme.brightTeal)
                        Text("Đang tính tuyến đường...")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(MapSearchTheme.chipText)
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 14)
                    .background(
                        Capsule(style: .continuous)
                            .fill(MapSearchTheme.surface)
                            .shadow(color: MapSearchTheme.shadow, radius: 10, x: 0, y: 3)
                    )
                }
                .transition(.opacity)
            }

            // ROUTE PREVIEW MODE UI (Flow A — sheet itself is native .sheet below)
            if nav.mode == .routePreview {
                VStack(spacing: 0) {
                    RouteEndpointPanel(
                        originName: nav.customOrigin?.name ?? "Vị trí của bạn",
                        destinationName: nav.destination?.name ?? "Điểm đến",
                        onTapOrigin: {
                            openRouteEndpointSearch(.origin)
                        },
                        onTapDestination: {
                            openRouteEndpointSearch(.destination)
                        },
                        onSwap: {
                            nav.swapEndpoints(userLocation: location.lastLocation)
                        },
                        onBack: {
                            withAnimation(overlayAnimation) {
                                nav.exitRoutePreview(returnToDetail: placeVM.selectedPlace != nil)
                            }
                        }
                    )
                    .padding(.top, 8)
                    .background(
                        GeometryReader { geo in
                            Color.clear
                                .onAppear { endpointPanelHeight = geo.size.height }
                                .onChange(of: geo.size.height) { _, h in endpointPanelHeight = h }
                        }
                    )
                    Spacer()
                }
                .transition(.opacity)
            }

            // ACTIVE NAVIGATION / ARRIVED MODE UI (Unified for Flow A & Flow B)
            if nav.mode == .activeNavigation || nav.mode == .arrived {
                ActiveNavigationView(coordinator: nav) {
                    withAnimation(overlayAnimation) {
                        simulator.stop()
                        nav.stopNavigation()
                        closePlaceDetail()
                    }
                }
                .transition(.opacity)

                if nav.mode == .activeNavigation {
                    simulatorControlsOverlay
                }
            }
        }
        .animation(overlayAnimation, value: nav.mode)
        .animation(overlayAnimation, value: searchModel.showSearchThisArea)
        .onChange(of: nav.mode) { _, newMode in
            router.hidesTabBar = (newMode != .exploring)
            location.setActiveNavigation(newMode == .activeNavigation, transportMode: nav.transportMode)
            if newMode != .activeNavigation {
                simulator.stop()
            } else if let loc = location.lastLocation {
                isFollowingUser = true
                moveCameraToUser(loc, distance: 700)
            }
        }
        .onChange(of: nav.activeRoute) { _, newRoute in
            if simulator.isRunning, let newRoute {
                simulator.syncRoute(newRoute)
            }
        }
        .onChange(of: nav.routeOptions.count) { _, _ in
            if nav.mode == .routePreview {
                fitCameraToRoutePreview()
            }
        }
        .onChange(of: placeVM.sheetDetent) { _, newDetent in
            // Only reposition after the native sheet finishes snapping (never during drag, never when expanded)
            guard nav.mode == .placeDetail,
                  newDetent != .expanded,
                  let selected = placeVM.selectedPlace else { return }
            let distance = currentCamera?.distance ?? 1100
            focusCamera(on: selected.coordinate, distance: distance, detent: newDetent)
        }
        .onChange(of: selectedMapFeature) { _, feature in
            guard let feature, nav.mode == .exploring || nav.mode == .placeDetail else { return }
            isFollowingUser = false
            searchModel.selectedPlace = nil
            placeVM.select(mapFeature: feature, userLocation: location.lastLocation)
            nav.mode = .placeDetail
            nav.routeError = nil
            focusCamera(on: feature.coordinate, distance: 1100, detent: .medium)
        }
        .sheet(
            isPresented: Binding(
                get: { nav.mode == .placeDetail && placeVM.selectedPlace != nil && !isSearchPresented },
                set: { presented in
                    // Only clear the POI when the user dismisses the sheet — never when temporarily hidden for Search (BUG-001)
                    if !presented && nav.mode == .placeDetail && !isSearchPresented {
                        closePlaceDetail()
                    }
                }
            )
        ) {
            if let selected = placeVM.selectedPlace {
                PlaceDetailSheet(
                    viewModel: placeVM,
                    isSaved: searchModel.isSaved(selected),
                    userLocation: location.lastLocation,
                    onToggleSave: {
                        searchModel.toggleSaved(selected)
                    },
                    onDirections: {
                        // Flow A: POI Detail -> Route Preview
                        nav.enterRoutePreview(destination: selected, userLocation: location.lastLocation)
                        fitCameraToRoutePreview()
                    },
                    onStartNavigation: {
                        // Flow B: Direct Start -> calculate route -> Active Navigation
                        nav.startDirectNavigation(
                            destination: selected,
                            userLocation: location.lastLocation,
                            band: activeBand,
                            model: model
                        )
                    },
                    onOpenLookAround: {
                        if let scene = placeVM.lookAroundScene {
                            lookAroundScene = scene
                            isLookAroundPresented = true
                        }
                    },
                    onClose: closePlaceDetail
                )
            }
        }
        .sheet(
            isPresented: Binding(
                get: { nav.mode == .routePreview && !isSearchPresented },
                set: { presented in
                    if !presented && nav.mode == .routePreview && !isSearchPresented {
                        withAnimation(overlayAnimation) {
                            nav.exitRoutePreview(returnToDetail: placeVM.selectedPlace != nil)
                        }
                    }
                }
            )
        ) {
            RoutePreviewSheet(
                coordinator: nav,
                userLocation: location.lastLocation,
                onStart: {
                    if nav.isOriginFarFromUser(location.lastLocation) {
                        showsOriginMismatchAlert = true
                    } else {
                        isFollowingUser = true
                        nav.startNavigationFromPreview(band: activeBand, model: model)
                        if let loc = location.lastLocation {
                            moveCameraToUser(loc, distance: 700)
                        }
                    }
                },
                onClose: {
                    withAnimation(overlayAnimation) {
                        nav.exitRoutePreview(returnToDetail: placeVM.selectedPlace != nil)
                    }
                }
            )
        }
        .fullScreenCover(
            isPresented: $isSearchCoverPresented,
            onDismiss: {
                // Restores PlaceDetailSheet (if nav.mode == .placeDetail) without resetting camera or POI
                isSearchPresented = false
                searchFromVoice = false
                routeSearchTarget = nil
            }
        ) {
            SearchOverlay(
                searchModel: searchModel,
                focusOnVoice: searchFromVoice,
                onClose: {
                    routeSearchTarget = nil
                    isSearchCoverPresented = false
                },
                onSelectResult: { place in
                    if let place {
                        if let target = routeSearchTarget {
                            applyRouteEndpointSelection(place, target: target)
                        } else {
                            openPlaceDetail(place)
                        }
                    }
                    routeSearchTarget = nil
                    isSearchCoverPresented = false
                },
                onSelectCategory: { category in
                    // Never auto-select first POI or teleport camera (BUG-021)
                    routeSearchTarget = nil
                    isSearchCoverPresented = false
                    searchModel.toggleCategory(
                        category,
                        userLocation: location.lastLocation,
                        isFollowingUser: isFollowingUser
                    )
                },
                onImportGoogleMaps: { imported in
                    routeSearchTarget = nil
                    isSearchCoverPresented = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
                        handleExternalImport(imported)
                    }
                },
                onSelectCurrentLocation: routeSearchTarget == .origin ? {
                    nav.updateOrigin(nil, userLocation: location.lastLocation)
                    routeSearchTarget = nil
                    isSearchCoverPresented = false
                } : nil
            )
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
                    nav.startDirectNavigation(
                        destination: result,
                        userLocation: location.lastLocation,
                        band: activeBand,
                        model: model
                    )
                },
                onClose: { isSavedPlacesPresented = false }
            )
        }
        .lookAroundViewer(isPresented: $isLookAroundPresented, initialScene: lookAroundScene)
        .onChange(of: nav.committedRouteGeneration) { _, _ in
            if nav.mode == .routePreview {
                fitCameraToRoutePreview()
            }
        }
        .onChange(of: nav.selectedRouteID) { _, _ in
            if nav.mode == .routePreview {
                fitCameraToRoutePreview()
            }
        }
        .onChange(of: model.link.phase) { _, newPhase in
            nav.handleLinkPhaseChange(newPhase)
            if !newPhase.isBusy {
                nav.flushPendingWatchAlertIfReady(band: activeBand, model: model)
            }
        }
        .onChange(of: location.lastLocation) { _, newLocation in
            guard let newLocation else { return }
            if nav.mode == .activeNavigation {
                guard !simulator.isRunning else { return }
                nav.updateProgress(with: newLocation, band: activeBand, model: model)
                if isFollowingUser {
                    moveCameraToUser(newLocation, distance: 650)
                }
            } else if !hasCenteredOnUserOnce {
                hasCenteredOnUserOnce = true
                moveCameraToUser(newLocation, distance: Self.defaultFollowDistance)
            } else if isFollowingUser && nav.mode == .exploring {
                moveCameraToUser(newLocation, distance: currentCamera?.distance ?? Self.defaultFollowDistance)
            }
        }
        .onAppear {
            #if DEBUG
            print("[MAP] NavigationMapView.onAppear (single Map instance)")
            #endif
            location.start()
            consumePendingExternalImports()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                consumePendingExternalImports()
            }
        }
        .modifier(
            NavigationAlertsModifier(
                pendingImportConfirmation: $pendingImportConfirmation,
                showsOriginMismatchAlert: $showsOriginMismatchAlert,
                importNoticeMessage: $importNoticeMessage,
                originName: nav.customOrigin?.name ?? "điểm tùy chỉnh",
                onConfirmExternalImport: { pending in
                    nav.stopNavigation()
                    applyExternalImport(pending)
                },
                onStartFromCurrentGPS: {
                    if let dest = nav.destination {
                        isFollowingUser = true
                        nav.startDirectNavigation(
                            destination: dest,
                            userLocation: location.lastLocation,
                            band: activeBand,
                            model: model
                        )
                    }
                },
                onKeepPreviewRoute: {
                    isFollowingUser = false
                    nav.startNavigationFromPreview(band: activeBand, model: model)
                }
            )
        )
        .onDisappear {
            location.stop()
            router.hidesTabBar = false
        }
    }

    // MARK: - Subviews

    private var simulatorControlsOverlay: some View {
        VStack {
            Spacer()
            HStack(spacing: 8) {
                if simulator.isRunning {
                    Button {
                        simulator.speedMultiplier = simulator.speedMultiplier == 1 ? 2 : (simulator.speedMultiplier == 2 ? 4 : 1)
                    } label: {
                        Text("\(Int(simulator.speedMultiplier))x")
                            .font(.system(size: 12, weight: .bold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Capsule().fill(MapSearchTheme.surface))
                    }
                    .buttonStyle(.plain)

                    Button {
                        simulator.injectAlleyNoise()
                    } label: {
                        Text("Nhiễu 15m")
                            .font(.system(size: 12, weight: .semibold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Capsule().fill(MapSearchTheme.surface))
                    }
                    .buttonStyle(.plain)

                    Button {
                        simulator.injectOffRouteDeviation()
                    } label: {
                        Text("Lệch 80m")
                            .font(.system(size: 12, weight: .semibold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Capsule().fill(Color.orange.opacity(0.9)))
                    }
                    .buttonStyle(.plain)

                    Button {
                        simulator.stop()
                    } label: {
                        Text("Dừng Sim")
                            .font(.system(size: 12, weight: .bold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Capsule().fill(Color.red.opacity(0.85)))
                    }
                    .buttonStyle(.plain)
                } else {
                    Spacer()
                    Button {
                        if let route = nav.activeRoute {
                            isFollowingUser = true
                            simulator.start(route: route) { simLoc in
                                nav.updateProgress(with: simLoc, band: activeBand, model: model)
                                location.headingManager.updateGPSCourse(simLoc, isActiveNavigation: true)
                                if isFollowingUser {
                                    moveCameraToUser(simLoc, distance: 650)
                                }
                            }
                        }
                    } label: {
                        Label("Giả lập (Test tại nhà)", systemImage: "play.fill")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(Capsule().fill(MapSearchTheme.surface))
                            .shadow(color: MapSearchTheme.shadow, radius: 5, x: 0, y: 2)
                    }
                    .buttonStyle(.plain)
                }
            }
            .foregroundStyle(MapSearchTheme.chipText)
            .padding(.horizontal, 14)
            .padding(.bottom, 126)
        }
    }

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
        let wasShowingSheet = (nav.mode == .placeDetail && placeVM.selectedPlace != nil)
        routeSearchTarget = nil
        searchFromVoice = voice
        // Immediately hide PlaceDetailSheet via binding guard without clearing selectedPlace (BUG-001)
        isSearchPresented = true
        if wasShowingSheet {
            // Wait briefly for UIKit sheet dismissal so presenting fullScreenCover never collides
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) {
                if isSearchPresented {
                    isSearchCoverPresented = true
                }
            }
        } else {
            isSearchCoverPresented = true
        }
    }

    private func openRouteEndpointSearch(_ target: RouteSearchTarget) {
        routeSearchTarget = target
        searchFromVoice = false
        isSearchPresented = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) {
            if isSearchPresented {
                isSearchCoverPresented = true
            }
        }
    }

    private func applyRouteEndpointSelection(_ place: MapPlaceResult, target: RouteSearchTarget) {
        switch target {
        case .origin:
            nav.updateOrigin(place, userLocation: location.lastLocation)
        case .destination:
            searchModel.selectedPlace = place
            placeVM.select(place: place)
            nav.updateDestination(place, userLocation: location.lastLocation)
        }
    }

    private func openPlaceDetail(_ place: MapPlaceResult) {
        isFollowingUser = false
        selectedMapFeature = nil
        searchModel.selectedPlace = place
        placeVM.select(place: place)
        nav.routeError = nil
        withAnimation(overlayAnimation) {
            nav.mode = .placeDetail
        }
        focusCamera(on: place.coordinate, distance: 1100, detent: .medium)
    }

    private func dropPin(at coordinate: CLLocationCoordinate2D) {
        let formatted = String(format: "%.6f, %.6f", coordinate.latitude, coordinate.longitude)
        let id = "pin-\(formatted)"
        let initialPlace = MapPlaceResult(
            id: id,
            name: "Ghim đã thả",
            subtitle: formatted,
            coordinate: coordinate,
            category: nil,
            sourceLabel: "Ghim thủ công"
        )
        openPlaceDetail(initialPlace)

        // Reverse geocode for display address ONLY — never replaces the user's dropped coordinate
        let geocoder = CLGeocoder()
        let loc = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        geocoder.reverseGeocodeLocation(loc) { placemarks, _ in
            guard let placemark = placemarks?.first else { return }
            let parts = [placemark.name, placemark.thoroughfare, placemark.subLocality, placemark.locality]
                .compactMap { $0 }
                .filter { !$0.isEmpty }
            var unique: [String] = []
            for p in parts where !unique.contains(p) { unique.append(p) }
            let address = unique.joined(separator: ", ")
            guard !address.isEmpty else { return }
            Task { @MainActor in
                guard placeVM.selectedPlace?.id == id else { return }
                let updated = MapPlaceResult(
                    id: id,
                    name: placemark.name ?? "Ghim đã thả",
                    subtitle: address,
                    coordinate: coordinate,
                    category: nil,
                    sourceLabel: "Ghim thủ công"
                )
                searchModel.selectedPlace = updated
                placeVM.select(place: updated)
            }
        }
    }

    private func closePlaceDetail() {
        withAnimation(overlayAnimation) {
            selectedMapFeature = nil
            searchModel.selectedPlace = nil
            placeVM.clear()
            nav.routeError = nil
            nav.mode = .exploring
        }
    }

    private func fitCameraToRoutePreview() {
        guard let route = nav.selectedRoute else { return }
        suppressNextPanExit = true

        // Compute visible map band from measured viewport, safe area, endpoint panel, and sheet detent.
        let screenHeight = max(mapViewportSize.height, 600)
        let topObstructionPts = max(mapSafeAreaInsets.top, 48) + max(endpointPanelHeight, 76) + 12
        let bottomObstructionPts = screenHeight * 0.37 + 16
        let topObstructionFraction = min(max(topObstructionPts / screenHeight, 0.14), 0.30)
        let bottomObstructionFraction = min(max(bottomObstructionPts / screenHeight, 0.32), 0.48)
        let visibleHeightFraction = max(1.0 - topObstructionFraction - bottomObstructionFraction, 0.28)

        let rect = route.polyline.boundingMapRect
        let horizontalPadRatio = 0.20
        let paddedWidth = max(rect.size.width * (1.0 + horizontalPadRatio * 2), 1400)

        let verticalBreathRatio = 0.18
        let desiredRouteHeight = max(rect.size.height * (1.0 + verticalBreathRatio), 900)
        let totalHeight = desiredRouteHeight / visibleHeightFraction

        let x = rect.midX - paddedWidth / 2
        let y = (rect.midY - desiredRouteHeight / 2) - totalHeight * topObstructionFraction

        let fitted = MKMapRect(x: x, y: y, width: paddedWidth, height: totalHeight)
        withAnimation(overlayAnimation) {
            position = .rect(fitted)
        }
    }

    /// Screen-space + heading-aware camera centering so the selected POI marker sits
    /// dead-center in the visible map band between the Search Bar and POI Detail Sheet.
    private func focusCamera(on coordinate: CLLocationCoordinate2D, distance: CLLocationDistance, detent: PlaceSheetDetent?) {
        suppressNextPanExit = true
        let heading = currentCamera?.heading ?? 0
        let pitch = currentCamera?.pitch ?? 0

        let centerCoordinate: CLLocationCoordinate2D
        if let detent, detent != .expanded {
            let screenHeight = max(mapViewportSize.height, 600)
            // Top obstruction: safe area + search bar padding (8) + search bar height (50) + breathing gap (8)
            let visibleTop = max(mapSafeAreaInsets.top, 48) + 66
            // Bottom obstruction: native sheet fraction height from bottom of screen
            let visibleBottom = screenHeight * (1.0 - detent.heightFraction())
            let visibleCenterY = (visibleTop + visibleBottom) / 2.0
            // Shift camera center DOWN on screen so the POI marker lands UP at visibleCenterY
            let screenShiftDownPoints = (screenHeight / 2.0) - visibleCenterY

            // Convert screen points to meters using MapKit's ~30° vertical FOV at current camera distance
            let verticalFOV = 30.0 * .pi / 180.0
            let visibleMetersHeight = 2.0 * distance * tan(verticalFOV / 2.0)
            let metersPerPoint = visibleMetersHeight / screenHeight
            let shiftMeters = screenShiftDownPoints * metersPerPoint

            // Rotate screen-down vector by camera heading so centering stays accurate when map is rotated
            let headingRad = heading * .pi / 180.0
            let northMeters = -shiftMeters * cos(headingRad)
            let eastMeters = -shiftMeters * sin(headingRad)
            let dLat = northMeters / 111_320.0
            let dLon = eastMeters / (111_320.0 * max(cos(coordinate.latitude * .pi / 180.0), 0.1))

            centerCoordinate = CLLocationCoordinate2D(
                latitude: coordinate.latitude + dLat,
                longitude: coordinate.longitude + dLon
            )
        } else {
            centerCoordinate = coordinate
        }

        let camera = MapCamera(
            centerCoordinate: centerCoordinate,
            distance: distance,
            heading: heading,
            pitch: pitch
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

    private func consumePendingExternalImports() {
        let items = ExternalImportQueue.shared.dequeueAll()
        if let latest = items.last {
            handleExternalImport(latest)
        }
    }

    private func handleExternalImport(_ imported: ExternalLocationImport) {
        if nav.mode == .activeNavigation {
            pendingImportConfirmation = imported
            return
        }
        applyExternalImport(imported)
    }

    private func applyExternalImport(_ imported: ExternalLocationImport) {
        guard imported.status == .resolved else {
            importNoticeMessage = imported.errorMessage ?? "Không thể nhập liên kết Google Maps này."
            return
        }

        if imported.importType == .directions {
            guard let dest = imported.destination, let destCoord = dest.coordinate else {
                importNoticeMessage = "Liên kết chỉ đường chưa có tọa độ điểm đến rõ ràng."
                return
            }
            let destPlace = MapPlaceResult(
                id: "gmaps-dir-dest-\(imported.id)",
                name: dest.name,
                subtitle: "Từ Google Maps",
                coordinate: destCoord,
                sourceLabel: "Google Maps"
            )
            let originPlace: MapPlaceResult?
            if let origin = imported.origin, let originCoord = origin.coordinate {
                originPlace = MapPlaceResult(
                    id: "gmaps-dir-orig-\(imported.id)",
                    name: origin.name,
                    subtitle: "Từ Google Maps",
                    coordinate: originCoord,
                    sourceLabel: "Google Maps"
                )
            } else {
                originPlace = nil
            }

            var notices: [String] = []
            if let unsupported = imported.travelMode?.unsupportedNotice {
                notices.append(unsupported)
            }
            if !imported.waypoints.isEmpty {
                notices.append("MapKit chỉ hỗ trợ tính lộ trình từ điểm xuất phát đến điểm đến chính (đã bỏ qua \(imported.waypoints.count) điểm dừng trung gian).")
            }
            if !notices.isEmpty {
                importNoticeMessage = notices.joined(separator: "\n")
            }

            isFollowingUser = false
            selectedMapFeature = nil
            searchModel.selectedPlace = destPlace
            placeVM.select(place: destPlace)
            nav.enterRoutePreview(
                origin: originPlace,
                destination: destPlace,
                preferredMode: imported.travelMode?.supportedMapKitMode,
                userLocation: location.lastLocation
            )
            return
        }

        if let customPlace = imported.asCustomMapPlace {
            openPlaceDetail(customPlace)
        } else {
            importNoticeMessage = imported.errorMessage ?? "Không tìm thấy tọa độ ghim chính xác từ liên kết."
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

private struct NavigationAlertsModifier: ViewModifier {
    @Binding var pendingImportConfirmation: ExternalLocationImport?
    @Binding var showsOriginMismatchAlert: Bool
    @Binding var importNoticeMessage: String?
    let originName: String
    let onConfirmExternalImport: (ExternalLocationImport) -> Void
    let onStartFromCurrentGPS: () -> Void
    let onKeepPreviewRoute: () -> Void

    private var pendingImportPresented: Binding<Bool> {
        Binding(
            get: { pendingImportConfirmation != nil },
            set: { isPresented in
                if !isPresented { pendingImportConfirmation = nil }
            }
        )
    }

    private var importNoticePresented: Binding<Bool> {
        Binding(
            get: { importNoticeMessage != nil },
            set: { isPresented in
                if !isPresented { importNoticeMessage = nil }
            }
        )
    }

    func body(content: Content) -> some View {
        content
            .alert("Thay đổi điểm đến?", isPresented: pendingImportPresented) {
                Button("Hủy", role: .cancel) {
                    pendingImportConfirmation = nil
                }
                Button("Chuyển đến") {
                    if let pending = pendingImportConfirmation {
                        pendingImportConfirmation = nil
                        onConfirmExternalImport(pending)
                    }
                }
            } message: {
                Text("Bạn đang trong phiên điều hướng. Bạn có muốn dừng chuyến hiện tại để mở địa điểm vừa nhập từ Google Maps?")
            }
            .alert("Điểm xuất phát khác vị trí hiện tại", isPresented: $showsOriginMismatchAlert) {
                Button("Dẫn từ vị trí hiện tại") {
                    onStartFromCurrentGPS()
                }
                Button("Giữ tuyến đã chọn") {
                    onKeepPreviewRoute()
                }
                Button("Hủy", role: .cancel) { }
            } message: {
                Text("Tuyến đường đang xem bắt đầu từ \(originName), không phải vị trí GPS hiện tại của bạn.")
            }
            .alert("Thông báo nhập liên kết", isPresented: importNoticePresented) {
                Button("OK", role: .cancel) {
                    importNoticeMessage = nil
                }
            } message: {
                Text(importNoticeMessage ?? "")
            }
    }
}

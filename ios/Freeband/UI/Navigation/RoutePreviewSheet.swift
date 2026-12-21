import CoreLocation
import MapKit
import SwiftUI

/// Native iOS 17 `UISheetPresentationController`-backed Route Preview Bottom Sheet.
/// Uses `.presentationDetents` + `.presentationBackgroundInteraction` so dragging is
/// hardware-accelerated at 60 FPS with zero map dimming and full map interaction behind it.
struct RoutePreviewSheet: View {
    @ObservedObject var coordinator: NavigationCoordinator
    let userLocation: CLLocation?
    let onStart: () -> Void
    let onClose: () -> Void

    @State private var presentationDetent: PresentationDetent = .fraction(0.37)
    @State private var showsWatchAlertOptions = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Header
            HStack {
                Text(coordinator.transportMode.title)
                    .font(.system(size: 19, weight: .bold))
                    .foregroundStyle(MapSearchTheme.chipText)
                Spacer()
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        showsWatchAlertOptions.toggle()
                    }
                } label: {
                    Image(systemName: "applewatch")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(showsWatchAlertOptions ? PlaceDetailTheme.brightTeal : MapSearchTheme.chipText)
                        .frame(width: 32, height: 32)
                        .background(Circle().fill(PlaceDetailTheme.iconButtonBackground))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Tùy chọn thông báo đồng hồ"))
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(MapSearchTheme.chipText)
                        .frame(width: 32, height: 32)
                        .background(Circle().fill(PlaceDetailTheme.iconButtonBackground))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Đóng xem trước tuyến đường"))
            }
            .padding(.horizontal, 16)
            .padding(.top, 20)

            // Transport mode selector
            TransportModeSelector(
                selectedMode: coordinator.transportMode,
                modeETAs: coordinator.modeETAs
            ) { mode in
                coordinator.setTransportMode(mode, userLocation: userLocation)
            }
            .padding(.horizontal, 16)

            // Real route preferences (Automobile & Motorcycle)
            if coordinator.transportMode == .automobile || coordinator.transportMode == .motorcycle {
                RoutePreferencesView(
                    avoidTolls: coordinator.avoidTolls,
                    avoidHighways: coordinator.avoidHighways,
                    onToggleTolls: { coordinator.toggleAvoidTolls(userLocation: userLocation) },
                    onToggleHighways: { coordinator.toggleAvoidHighways(userLocation: userLocation) }
                )
            }

            if coordinator.transportMode == .motorcycle {
                ValhallaConfigRow(onApply: {
                    coordinator.calculateRoutes(userLocation: userLocation)
                })
                .padding(.horizontal, 16)
            }

            // Summary / loading / error
            Group {
                if coordinator.isLoadingRoutes {
                    HStack(spacing: 10) {
                        ProgressView()
                            .tint(PlaceDetailTheme.brightTeal)
                        Text("Đang tính tuyến đường...")
                            .font(.system(size: 14))
                            .foregroundStyle(MapSearchTheme.secondaryText)
                    }
                    .padding(.vertical, 8)
                } else if let route = coordinator.selectedRoute {
                    RouteSummaryView(
                        route: route,
                        isRecommended: coordinator.isSelectedRouteRecommended
                    )
                } else if let err = coordinator.routeError {
                    Text(err)
                        .font(.system(size: 14))
                        .foregroundStyle(MapSearchTheme.secondaryText)
                        .padding(.vertical, 6)
                }
            }
            .padding(.horizontal, 16)

            // Action bar
            RouteActionBar(
                isTripSaved: coordinator.isCurrentTripSaved,
                isStartEnabled: coordinator.selectedRoute != nil && !coordinator.isLoadingRoutes,
                onStart: onStart,
                onToggleSaveTrip: { coordinator.toggleSaveCurrentTrip() }
            )
            .padding(.horizontal, 16)

            if showsWatchAlertOptions {
                WatchAlertSettingsCard(engine: coordinator.alertEngine)
                    .padding(.horizontal, 16)
                    .padding(.top, 4)
            }

            Spacer(minLength: 8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .presentationDetents([.fraction(0.37), .medium], selection: $presentationDetent)
        .presentationBackgroundInteraction(.enabled(upThrough: .medium))
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(24)
        .presentationBackground(PlaceDetailTheme.sheetBackground)
    }
}

/// Compact 3-mode alert selector for Redmi Watch 5 Active (Minimal / Standard / Detailed + latency tuning).
private struct WatchAlertSettingsCard: View {
    @ObservedObject var engine: WatchNavigationAlertEngine

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Thông báo Redmi Watch")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(MapSearchTheme.chipText)
                Spacer()
                Text("Độ trễ: \(String(format: "%.1fs", engine.estimatedLatencySeconds))")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(PlaceDetailTheme.brightTeal)
            }

            HStack(spacing: 8) {
                ForEach(WatchAlertVerbosity.allCases) { mode in
                    let active = engine.verbosity == mode
                    Button {
                        engine.verbosity = mode
                    } label: {
                        Text(mode.title)
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(active ? PlaceDetailTheme.brightTealText : MapSearchTheme.chipText)
                            .frame(maxWidth: .infinity)
                            .frame(height: 30)
                            .background(
                                Capsule(style: .continuous)
                                    .fill(active ? PlaceDetailTheme.brightTeal : PlaceDetailTheme.iconButtonBackground)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }

            Text(engine.verbosity.subtitle)
                .font(.system(size: 11.5))
                .foregroundStyle(MapSearchTheme.secondaryText)

            Slider(value: $engine.estimatedLatencySeconds, in: 0...6, step: 0.5)
                .tint(PlaceDetailTheme.brightTeal)
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(PlaceDetailTheme.cardBackground)
        )
    }
}

/// Compact self-hosted Valhalla endpoint & costing profile configuration for true motorcycle routing.
private struct ValhallaConfigRow: View {
    @AppStorage(ValhallaRoutingProvider.serverURLKey) private var serverURL = ""
    @AppStorage(ValhallaRoutingProvider.profileKey) private var profileRaw = ValhallaCostingProfile.motorcycle.rawValue
    var onApply: () -> Void

    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    expanded.toggle()
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "server.rack")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(PlaceDetailTheme.brightTeal)
                    Text(serverURL.isEmpty ? "Cấu hình máy chủ Valhalla (Xe máy)" : "Valhalla: \(profileRaw)")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(MapSearchTheme.chipText)
                        .lineLimit(1)
                    Spacer()
                    Image(systemName: expanded ? "chevron.up" : "chevron.down")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(MapSearchTheme.secondaryText)
                }
            }
            .buttonStyle(.plain)

            if expanded {
                TextField("http://192.168.1.x:8002", text: $serverURL)
                    .font(.system(size: 13))
                    .foregroundStyle(MapSearchTheme.chipText)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                    .padding(.horizontal, 10)
                    .frame(height: 34)
                    .background(RoundedRectangle(cornerRadius: 8).fill(MapSearchTheme.surface))

                HStack(spacing: 8) {
                    ForEach(ValhallaCostingProfile.allCases) { p in
                        let active = profileRaw == p.rawValue
                        Button {
                            profileRaw = p.rawValue
                            onApply()
                        } label: {
                            Text(p.shortTitle)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(active ? PlaceDetailTheme.brightTealText : MapSearchTheme.chipText)
                                .frame(maxWidth: .infinity)
                                .frame(height: 28)
                                .background(
                                    Capsule(style: .continuous)
                                        .fill(active ? PlaceDetailTheme.brightTeal : PlaceDetailTheme.iconButtonBackground)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                    Button("Áp dụng", action: onApply)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(PlaceDetailTheme.brightTeal)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(PlaceDetailTheme.cardBackground)
        )
    }
}

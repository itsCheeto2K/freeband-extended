import CoreLocation
import MapKit
import SwiftUI

/// Non-dimming bottom sheet (`#141414` Dark Mode) for Route Preview.
struct RoutePreviewSheet: View {
    @ObservedObject var coordinator: NavigationCoordinator
    let userLocation: CLLocation?
    let onStart: () -> Void
    let onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Grab handle
            HStack {
                Spacer()
                Capsule()
                    .fill(PlaceDetailTheme.grabIndicator)
                    .frame(width: 40, height: 4)
                Spacer()
            }
            .padding(.top, 9)

            // Header
            HStack {
                Text(coordinator.transportMode.title)
                    .font(.system(size: 19, weight: .bold))
                    .foregroundStyle(MapSearchTheme.chipText)
                Spacer()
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

            // Transport mode selector
            TransportModeSelector(
                selectedMode: coordinator.transportMode,
                modeETAs: coordinator.modeETAs
            ) { mode in
                coordinator.setTransportMode(mode, userLocation: userLocation)
            }
            .padding(.horizontal, 16)

            // Real route preferences (Automobile only)
            if coordinator.transportMode == .automobile {
                RoutePreferencesView(
                    avoidTolls: coordinator.avoidTolls,
                    avoidHighways: coordinator.avoidHighways,
                    onToggleTolls: { coordinator.toggleAvoidTolls(userLocation: userLocation) },
                    onToggleHighways: { coordinator.toggleAvoidHighways(userLocation: userLocation) }
                )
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
            .padding(.bottom, 22)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(
            UnevenRoundedRectangle(
                topLeadingRadius: 24,
                bottomLeadingRadius: 0,
                bottomTrailingRadius: 0,
                topTrailingRadius: 24,
                style: .continuous
            )
            .fill(PlaceDetailTheme.sheetBackground)
            .shadow(color: Color.black.opacity(0.35), radius: 14, x: 0, y: -4)
        )
    }
}

import MapKit
import SwiftUI

/// Floating two-row Origin & Destination panel (`#303134` Dark Mode) replacing the Search Bar in Route Preview.
struct RouteEndpointPanel: View {
    let originName: String
    let destinationName: String
    let onSwap: () -> Void
    let onBack: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Button(action: onBack) {
                Image(systemName: "chevron.backward")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(MapSearchTheme.chipText)
                    .frame(width: 28, height: 48)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Quay lại"))

            // Vertical endpoint dots + dotted connector
            VStack(spacing: 3) {
                Circle()
                    .fill(Color(hex: 0x4285F4))
                    .frame(width: 10, height: 10)
                    .overlay(Circle().strokeBorder(Color.white, lineWidth: 1.5))

                VStack(spacing: 3) {
                    ForEach(0..<3, id: \.self) { _ in
                        Circle()
                            .fill(MapSearchTheme.secondaryText)
                            .frame(width: 2.5, height: 2.5)
                    }
                }

                Image(systemName: "mappin.circle.fill")
                    .font(.system(size: 14))
                    .foregroundStyle(PlaceDetailTheme.selectedPinRed)
            }
            .frame(width: 16)

            // Two text rows separated by divider
            VStack(alignment: .leading, spacing: 0) {
                Text(originName)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(MapSearchTheme.chipText)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, minHeight: 34, alignment: .leading)

                Rectangle()
                    .fill(MapSearchTheme.divider)
                    .frame(height: 0.7)

                Text(destinationName)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(MapSearchTheme.chipText)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, minHeight: 34, alignment: .leading)
            }

            Button(action: onSwap) {
                Image(systemName: "arrow.up.arrow.down")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(MapSearchTheme.chipText)
                    .frame(width: 34, height: 48)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Đảo chiều điểm đi và điểm đến"))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(MapSearchTheme.surface)
                .shadow(color: MapSearchTheme.shadow, radius: 10, x: 0, y: 3)
        )
        .padding(.horizontal, 14)
    }
}

/// Horizontal selector for genuinely supported Apple MapKit transport modes.
/// (Motorcycle and Cycling are omitted rather than faking automobile routes.)
struct TransportModeSelector: View {
    let selectedMode: PlaceTransportMode
    let modeETAs: [PlaceTransportMode: String]
    let onSelect: (PlaceTransportMode) -> Void

    var body: some View {
        HStack(spacing: 0) {
            ForEach(PlaceTransportMode.allCases) { mode in
                let active = selectedMode == mode
                Button {
                    onSelect(mode)
                } label: {
                    VStack(spacing: 4) {
                        HStack(spacing: 5) {
                            Image(systemName: mode.systemImage)
                                .font(.system(size: 14, weight: .semibold))
                            if let eta = modeETAs[mode] {
                                Text(eta)
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .lineLimit(1)
                            } else {
                                Text(mode.title)
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .lineLimit(1)
                            }
                        }
                        .foregroundStyle(active ? PlaceDetailTheme.brightTeal : MapSearchTheme.secondaryText)

                        Rectangle()
                            .fill(active ? PlaceDetailTheme.brightTeal : Color.clear)
                            .frame(height: 2.5)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)
                }
                .buttonStyle(.plain)
            }
        }
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(MapSearchTheme.divider)
                .frame(height: 0.5)
        }
    }
}

/// Filter chips backed by real `MKDirections.Request` preferences (`tollPreference`, `highwayPreference`).
struct RoutePreferencesView: View {
    let avoidTolls: Bool
    let avoidHighways: Bool
    let onToggleTolls: () -> Void
    let onToggleHighways: () -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                prefChip(title: "Tránh trạm thu phí", isOn: avoidTolls, action: onToggleTolls)
                prefChip(title: "Tránh cao tốc", isOn: avoidHighways, action: onToggleHighways)
            }
            .padding(.horizontal, 16)
        }
    }

    private func prefChip(title: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: isOn ? "checkmark.circle.fill" : "slider.horizontal.3")
                    .font(.system(size: 12, weight: .semibold))
                Text(title)
                    .font(.system(size: 12.5, weight: .semibold))
            }
            .foregroundStyle(isOn ? PlaceDetailTheme.brightTealText : MapSearchTheme.chipText)
            .padding(.horizontal, 12)
            .frame(height: 32)
            .background(
                Capsule(style: .continuous)
                    .fill(isOn ? PlaceDetailTheme.brightTeal : PlaceDetailTheme.iconButtonBackground)
            )
        }
        .buttonStyle(.plain)
    }
}

/// Prominent ETA summary block for the currently selected route.
struct RouteSummaryView: View {
    let route: NormalizedRoute
    let isRecommended: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(NavigationCoordinator.formatDuration(route.expectedTravelTime))
                    .font(.system(size: 30, weight: .bold))
                    .foregroundStyle(PlaceDetailTheme.brightTeal)

                Text("(\(NavigationCoordinator.formatDistance(route.distanceMeters)))")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(MapSearchTheme.secondaryText)

                Spacer()
            }

            HStack(spacing: 6) {
                Text("Đến lúc \(NavigationCoordinator.formatArrival(in: route.expectedTravelTime))")
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(MapSearchTheme.chipText)

                if !route.summaryName.isEmpty {
                    Text("· qua \(route.summaryName)")
                        .font(.system(size: 13.5))
                        .foregroundStyle(MapSearchTheme.secondaryText)
                        .lineLimit(1)
                }
            }

            HStack(spacing: 8) {
                if isRecommended {
                    Text("Tuyến đường đề xuất")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(PlaceDetailTheme.brightTeal)
                }
                Text(route.dataProvenance)
                    .font(.system(size: 11.5))
                    .foregroundStyle(MapSearchTheme.secondaryText)
            }
            .padding(.top, 2)
        }
    }
}

/// Capsule action buttons inside Route Preview sheet: Start (primary bright teal) and Save trip.
struct RouteActionBar: View {
    let isTripSaved: Bool
    let isStartEnabled: Bool
    let onStart: () -> Void
    let onToggleSaveTrip: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Button(action: onStart) {
                HStack(spacing: 7) {
                    Image(systemName: "location.north.fill")
                        .font(.system(size: 14, weight: .semibold))
                    Text("Bắt đầu")
                        .font(.system(size: 15.5, weight: .semibold))
                }
                .foregroundStyle(PlaceDetailTheme.brightTealText)
                .padding(.horizontal, 22)
                .frame(height: 42)
                .background(
                    Capsule(style: .continuous)
                        .fill(isStartEnabled ? PlaceDetailTheme.brightTeal : PlaceDetailTheme.iconButtonBackground)
                )
            }
            .buttonStyle(.plain)
            .disabled(!isStartEnabled)

            Button(action: onToggleSaveTrip) {
                HStack(spacing: 6) {
                    Image(systemName: isTripSaved ? "bookmark.fill" : "bookmark")
                        .font(.system(size: 14, weight: .semibold))
                    Text(isTripSaved ? "Đã lưu" : "Lưu")
                        .font(.system(size: 14.5, weight: .semibold))
                }
                .foregroundStyle(isTripSaved ? PlaceDetailTheme.brightTeal : MapSearchTheme.chipText)
                .padding(.horizontal, 16)
                .frame(height: 42)
                .background(
                    Capsule(style: .continuous)
                        .fill(PlaceDetailTheme.iconButtonBackground)
                )
            }
            .buttonStyle(.plain)

            Spacer()
        }
    }
}

/// Floating ETA label rendered on the midpoint of each route polyline in Route Preview.
struct RouteETALabel: View {
    let durationText: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(durationText)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(isSelected ? PlaceDetailTheme.brightTealText : Color.white)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(
                    Capsule(style: .continuous)
                        .fill(isSelected ? PlaceDetailTheme.brightTeal : Color(hex: 0x1F3A52).opacity(0.92))
                        .shadow(color: Color.black.opacity(0.32), radius: 4, x: 0, y: 2)
                )
        }
        .buttonStyle(.plain)
    }
}

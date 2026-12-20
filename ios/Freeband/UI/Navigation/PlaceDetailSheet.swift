import CoreLocation
import MapKit
import SwiftUI
import UIKit

/// Non-dimming, 3-detent (Collapsed / Medium / Expanded) draggable Place Detail Bottom Sheet
/// inspired by `mediumsheet.svg` and `expandedsheet.svg`.
struct PlaceDetailSheet: View {
    @ObservedObject var viewModel: PlaceDetailViewModel
    let isSaved: Bool
    let userLocation: CLLocation?
    let onToggleSave: () -> Void
    let onStartNavigation: () -> Void
    let onOpenLookAround: () -> Void
    let onClose: () -> Void

    @State private var selectedTab: PlaceDetailTab = .overview
    @State private var dragTranslation: CGFloat = 0
    @State private var showShareSheet = false
    @State private var toastText: String?

    private var availableTabs: [PlaceDetailTab] {
        guard let details = viewModel.placeDetails else { return [.overview] }
        return details.hasAdditionalInfo ? [.overview, .info] : [.overview]
    }

    private var distanceText: String? {
        guard let userLocation, let coord = viewModel.placeDetails?.coordinate else { return nil }
        let target = CLLocation(latitude: coord.latitude, longitude: coord.longitude)
        let meters = userLocation.distance(from: target)
        if meters < 1000 {
            return String(format: "%.0f m", meters)
        }
        return String(format: "%.1f km", meters / 1000)
    }

    var body: some View {
        GeometryReader { geo in
            let maxHeight = geo.size.height
            let baseHeight = maxHeight * viewModel.sheetDetent.heightFraction()
            let currentHeight = min(
                max(baseHeight - dragTranslation, maxHeight * 0.18),
                maxHeight * 0.94
            )

            VStack(spacing: 0) {
                Spacer(minLength: 0)

                VStack(alignment: .leading, spacing: 0) {
                    // Drag handle + Header act as the drag zone for smooth snapping
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Spacer()
                            Capsule()
                                .fill(PlaceDetailTheme.grabIndicator)
                                .frame(width: 40, height: 4)
                            Spacer()
                        }
                        .padding(.top, 9)

                        if let details = viewModel.placeDetails {
                            PlaceHeaderView(
                                details: details,
                                isSaved: isSaved,
                                distanceText: viewModel.routePreview?.formattedDistance ?? distanceText,
                                etaText: viewModel.routePreview?.formattedDuration,
                                onToggleSave: onToggleSave,
                                onShare: { showShareSheet = true },
                                onClose: onClose
                            )
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 12)
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 6)
                            .onChanged { value in
                                dragTranslation = value.translation.height
                            }
                            .onEnded { value in
                                snapDetent(
                                    projectedEndHeight: baseHeight - value.predictedEndTranslation.height,
                                    totalHeight: maxHeight
                                )
                                dragTranslation = 0
                            }
                    )

                    if viewModel.isLoadingPlaceDetails {
                        HStack(spacing: 8) {
                            ProgressView()
                                .scaleEffect(0.85)
                                .tint(PlaceDetailTheme.brightTeal)
                            Text("Đang tải thông tin địa điểm...")
                                .font(.system(size: 12.5))
                                .foregroundStyle(MapSearchTheme.secondaryText)
                        }
                        .padding(.horizontal, 16)
                        .padding(.bottom, 8)
                    }

                    if let details = viewModel.placeDetails, viewModel.sheetDetent != .collapsed {
                        PlaceActionBar(
                            details: details,
                            onDirections: {
                                viewModel.openRoutePreview(from: userLocation)
                            },
                            onStart: onStartNavigation,
                            onShare: { showShareSheet = true }
                        )
                        .padding(.bottom, 12)
                    }

                    if viewModel.isShowingRoutePreview && viewModel.sheetDetent != .collapsed {
                        routePreviewSection
                            .padding(.horizontal, 16)
                            .padding(.bottom, 12)
                    }

                    if viewModel.sheetDetent != .collapsed, let details = viewModel.placeDetails {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 14) {
                                PlacePhotoGallery(
                                    lookAroundScene: viewModel.lookAroundScene,
                                    onOpenLookAround: onOpenLookAround
                                )

                                if viewModel.sheetDetent == .expanded && availableTabs.count > 1 {
                                    PlaceDetailTabBar(tabs: availableTabs, selectedTab: $selectedTab)
                                }

                                if selectedTab == .info && viewModel.sheetDetent == .expanded {
                                    VStack(spacing: 10) {
                                        if let category = details.categoryTitle {
                                            PlaceInformationRow(systemImage: "tag.fill", title: "Danh mục", value: category)
                                        }
                                        PlaceOpeningHoursView(timeZoneIdentifier: details.timeZoneIdentifier)
                                        PlaceInformationRow(
                                            systemImage: "location.north.circle",
                                            title: "Tọa độ địa lý",
                                            value: details.formattedCoordinates,
                                            trailingIcon: "doc.on.doc"
                                        ) {
                                            copyToClipboard(details.formattedCoordinates, message: "Đã sao chép tọa độ")
                                        }
                                    }
                                } else {
                                    PlaceOverviewView(
                                        details: details,
                                        distanceText: viewModel.routePreview?.formattedDistance ?? distanceText,
                                        etaText: viewModel.routePreview?.formattedDuration,
                                        lookAroundScene: viewModel.sheetDetent == .expanded ? nil : viewModel.lookAroundScene,
                                        onOpenLookAround: onOpenLookAround,
                                        onCopy: { text, msg in copyToClipboard(text, message: msg) }
                                    )
                                }

                                if let err = viewModel.placeDetailsError {
                                    Text(err)
                                        .font(.system(size: 12.5))
                                        .foregroundStyle(MapSearchTheme.secondaryText)
                                }
                            }
                            .padding(.horizontal, 16)
                            .padding(.bottom, 28)
                        }
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: currentHeight, alignment: .top)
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
                .overlay(alignment: .top) {
                    if let toastText {
                        Text(toastText)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(Capsule(style: .continuous).fill(Color.black.opacity(0.8)))
                            .offset(y: -44)
                            .transition(.opacity)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .ignoresSafeArea(edges: .bottom)
        }
        .sheet(isPresented: $showShareSheet) {
            if let text = viewModel.placeDetails?.shareText {
                PlaceShareActivityView(items: [text])
            }
        }
    }

    private var routePreviewSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                ForEach(PlaceTransportMode.allCases) { mode in
                    let active = viewModel.selectedTransportMode == mode
                    Button {
                        viewModel.openRoutePreview(from: userLocation, mode: mode)
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: mode.systemImage)
                                .font(.system(size: 12.5, weight: .semibold))
                            Text(mode.title)
                                .font(.system(size: 12.5, weight: .semibold))
                        }
                        .foregroundStyle(active ? PlaceDetailTheme.brightTealText : MapSearchTheme.chipText)
                        .padding(.horizontal, 12)
                        .frame(height: 32)
                        .background(
                            Capsule(style: .continuous)
                                .fill(active ? PlaceDetailTheme.brightTeal : PlaceDetailTheme.iconButtonBackground)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }

            if viewModel.isLoadingRoute {
                HStack(spacing: 8) {
                    ProgressView()
                        .scaleEffect(0.85)
                        .tint(PlaceDetailTheme.brightTeal)
                    Text("Đang tính lộ trình...")
                        .font(.system(size: 13))
                        .foregroundStyle(MapSearchTheme.secondaryText)
                }
            } else if let preview = viewModel.routePreview {
                HStack(spacing: 10) {
                    Text(preview.formattedDuration)
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(PlaceDetailTheme.brightTeal)
                    Text("(\(preview.formattedDistance))")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(MapSearchTheme.secondaryText)
                    Spacer()
                }
            } else if let routeError = viewModel.routeError {
                Text(routeError)
                    .font(.system(size: 13))
                    .foregroundStyle(MapSearchTheme.secondaryText)
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(PlaceDetailTheme.cardBackground)
        )
    }

    private func snapDetent(projectedEndHeight: CGFloat, totalHeight: CGFloat) {
        let fraction = projectedEndHeight / max(totalHeight, 1)
        let target: PlaceSheetDetent
        if fraction < 0.34 {
            target = .collapsed
        } else if fraction < 0.70 {
            target = .medium
        } else {
            target = .expanded
        }
        withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) {
            viewModel.sheetDetent = target
        }
    }

    private func copyToClipboard(_ text: String, message: String) {
        UIPasteboard.general.string = text
        withAnimation(.easeInOut(duration: 0.2)) {
            toastText = message
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
            withAnimation(.easeInOut(duration: 0.2)) {
                if toastText == message { toastText = nil }
            }
        }
    }
}

private struct PlaceShareActivityView: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

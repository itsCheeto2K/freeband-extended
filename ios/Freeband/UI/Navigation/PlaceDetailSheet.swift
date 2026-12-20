import CoreLocation
import MapKit
import SwiftUI
import UIKit

/// 60 FPS non-dimming, 3-detent (Collapsed / Medium / Expanded) Place Detail Bottom Sheet.
/// Uses GPU-composited `.offset(y:)` with `@GestureState` instead of mutating `frame(height:)`,
/// and keeps child content (including `LookAroundPreview`) mounted so dragging never stutters.
struct PlaceDetailSheet: View {
    @ObservedObject var viewModel: PlaceDetailViewModel
    let isSaved: Bool
    let userLocation: CLLocation?
    let onToggleSave: () -> Void
    let onDirections: () -> Void
    let onStartNavigation: () -> Void
    let onOpenLookAround: () -> Void
    let onClose: () -> Void

    @State private var selectedTab: PlaceDetailTab = .overview
    @GestureState private var dragTranslation: CGFloat = 0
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
            let sheetHeight = maxHeight * 0.92
            let restingOffset = offsetFor(detent: viewModel.sheetDetent, totalHeight: maxHeight, sheetHeight: sheetHeight)
            let liveOffset = min(
                max(restingOffset + dragTranslation, 0),
                sheetHeight - maxHeight * 0.18
            )

            VStack(alignment: .leading, spacing: 0) {
                // Drag handle + Header act as the dedicated drag zone (never conflicts with ScrollView)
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
                            distanceText: distanceText,
                            etaText: nil,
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
                    DragGesture(minimumDistance: 5)
                        .updating($dragTranslation) { value, state, _ in
                            state = value.translation.height
                        }
                        .onEnded { value in
                            snapDetent(
                                projectedOffset: restingOffset + value.predictedEndTranslation.height,
                                totalHeight: maxHeight,
                                sheetHeight: sheetHeight
                            )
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

                // Keep content mounted across detents (fade gently at collapsed) so dragging stays 60 FPS
                Group {
                    if let details = viewModel.placeDetails {
                        PlaceActionBar(
                            details: details,
                            onDirections: onDirections,
                            onStart: onStartNavigation,
                            onShare: { showShareSheet = true }
                        )
                        .padding(.bottom, 12)

                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: 14) {
                                PlacePhotoGallery(
                                    lookAroundScene: viewModel.lookAroundScene,
                                    onOpenLookAround: onOpenLookAround
                                )

                                if availableTabs.count > 1 {
                                    PlaceDetailTabBar(tabs: availableTabs, selectedTab: $selectedTab)
                                }

                                if selectedTab == .info {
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
                                        distanceText: distanceText,
                                        etaText: nil,
                                        lookAroundScene: nil,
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
                            .padding(.bottom, 32)
                        }
                        .scrollDisabled(viewModel.sheetDetent == .collapsed)
                    }
                }
                .opacity(viewModel.sheetDetent == .collapsed ? 0.0 : 1.0)
                .allowsHitTesting(viewModel.sheetDetent != .collapsed)
            }
            .frame(maxWidth: .infinity)
            .frame(height: sheetHeight, alignment: .top)
            .background(
                UnevenRoundedRectangle(
                    topLeadingRadius: 24,
                    bottomLeadingRadius: 0,
                    bottomTrailingRadius: 0,
                    topTrailingRadius: 24,
                    style: .continuous
                )
                .fill(PlaceDetailTheme.sheetBackground)
                .overlay(
                    UnevenRoundedRectangle(
                        topLeadingRadius: 24,
                        bottomLeadingRadius: 0,
                        bottomTrailingRadius: 0,
                        topTrailingRadius: 24,
                        style: .continuous
                    )
                    .strokeBorder(MapSearchTheme.divider, lineWidth: 0.75)
                )
                .shadow(color: Color.black.opacity(0.24), radius: 8, x: 0, y: -2)
            )
            .compositingGroup()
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
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            .offset(y: liveOffset)
            .animation(.interactiveSpring(response: 0.30, dampingFraction: 0.86), value: viewModel.sheetDetent)
            .ignoresSafeArea(edges: .bottom)
        }
        .sheet(isPresented: $showShareSheet) {
            if let text = viewModel.placeDetails?.shareText {
                PlaceShareActivityView(items: [text])
            }
        }
    }

    private func offsetFor(detent: PlaceSheetDetent, totalHeight: CGFloat, sheetHeight: CGFloat) -> CGFloat {
        let visibleHeight = totalHeight * detent.heightFraction()
        return max(0, sheetHeight - visibleHeight)
    }

    private func snapDetent(projectedOffset: CGFloat, totalHeight: CGFloat, sheetHeight: CGFloat) {
        let projectedVisible = sheetHeight - projectedOffset
        let fraction = projectedVisible / max(totalHeight, 1)
        let target: PlaceSheetDetent
        if fraction < 0.34 {
            target = .collapsed
        } else if fraction < 0.70 {
            target = .medium
        } else {
            target = .expanded
        }
        #if DEBUG
        if viewModel.sheetDetent != target {
            print("[SHEET] detent \(viewModel.sheetDetent) -> \(target)")
        }
        #endif
        viewModel.sheetDetent = target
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

import CoreLocation
import MapKit
import SwiftUI
import UIKit

/// Native iOS 17 `UISheetPresentationController`-backed Place Detail Bottom Sheet.
/// Uses `.presentationDetents` + `.presentationBackgroundInteraction` so dragging runs
/// natively in CoreAnimation's render server at 60 FPS with zero map dimming and full
/// map interaction behind Collapsed & Medium detents.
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
    @State private var presentationDetent: PresentationDetent = .fraction(0.48)
    @State private var showShareSheet = false
    @State private var toastText: String?

    private static let collapsedDetent: PresentationDetent = .fraction(0.23)
    private static let mediumDetent: PresentationDetent = .fraction(0.48)
    private static let expandedDetent: PresentationDetent = .large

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
        VStack(alignment: .leading, spacing: 0) {
            // Header
            VStack(alignment: .leading, spacing: 10) {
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
            .padding(.top, 20)
            .padding(.bottom, 12)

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
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .overlay(alignment: .bottom) {
            if let toastText {
                Text(toastText)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Capsule(style: .continuous).fill(Color.black.opacity(0.84)))
                    .padding(.bottom, 24)
                    .transition(.opacity)
            }
        }
        .presentationDetents(
            [Self.collapsedDetent, Self.mediumDetent, Self.expandedDetent],
            selection: $presentationDetent
        )
        .presentationBackgroundInteraction(.enabled(upThrough: Self.mediumDetent))
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(24)
        .presentationBackground(PlaceDetailTheme.sheetBackground)
        .interactiveDismissDisabled(false)
        .onChange(of: presentationDetent) { _, newDetent in
            if newDetent == Self.collapsedDetent {
                viewModel.sheetDetent = .collapsed
            } else if newDetent == Self.mediumDetent {
                viewModel.sheetDetent = .medium
            } else {
                viewModel.sheetDetent = .expanded
            }
            #if DEBUG
            print("[SHEET] native detent -> \(viewModel.sheetDetent)")
            #endif
        }
        .sheet(isPresented: $showShareSheet) {
            if let text = viewModel.placeDetails?.shareText {
                PlaceShareActivityView(items: [text])
            }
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

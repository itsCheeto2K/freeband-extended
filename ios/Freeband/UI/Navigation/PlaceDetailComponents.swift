import CoreLocation
import MapKit
import SwiftUI
import UIKit

/// Header matching `mediumsheet.svg` / `expandedsheet.svg`:
/// Title (22pt bold, max 3 lines) + circular Bookmark, Share, and Close buttons.
struct PlaceHeaderView: View {
    let details: PlaceDetails
    let isSaved: Bool
    let distanceText: String?
    let etaText: String?
    let onToggleSave: () -> Void
    let onShare: () -> Void
    let onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 10) {
                Text(details.name)
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(MapSearchTheme.chipText)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)

                HStack(spacing: 8) {
                    headerIconButton(
                        systemImage: isSaved ? "bookmark.fill" : "bookmark",
                        tint: isSaved ? PlaceDetailTheme.brightTeal : MapSearchTheme.chipText,
                        label: isSaved ? "Bỏ lưu" : "Lưu địa điểm",
                        action: onToggleSave
                    )
                    headerIconButton(
                        systemImage: "square.and.arrow.up",
                        tint: MapSearchTheme.chipText,
                        label: "Chia sẻ",
                        action: onShare
                    )
                    headerIconButton(
                        systemImage: "xmark",
                        tint: MapSearchTheme.chipText,
                        label: "Đóng",
                        action: onClose
                    )
                }
            }

            // Show only metadata backed by real MapKit/GPS data
            let metaParts = [details.categoryTitle, distanceText, etaText].compactMap { $0 }.filter { !$0.isEmpty }
            if !metaParts.isEmpty {
                Text(metaParts.joined(separator: " · "))
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(MapSearchTheme.secondaryText)
                    .lineLimit(2)
            }

            if let source = details.sourceLabel, !source.isEmpty {
                HStack(spacing: 4) {
                    Image(systemName: "link")
                        .font(.system(size: 11, weight: .semibold))
                    Text("Từ \(source)")
                        .font(.system(size: 12, weight: .semibold))
                }
                .foregroundStyle(PlaceDetailTheme.brightTeal)
            }

            if !details.address.isEmpty {
                Text(details.address)
                    .font(.system(size: 13))
                    .foregroundStyle(MapSearchTheme.secondaryText)
                    .lineLimit(2)
            }
        }
    }

    private func headerIconButton(
        systemImage: String,
        tint: Color,
        label: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 34, height: 34)
                .background(Circle().fill(PlaceDetailTheme.iconButtonBackground))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(label))
    }
}

/// Horizontal scrolling capsule quick action buttons:
/// Đường đi (bright teal), Bắt đầu (dark teal), Gọi điện (when available), Website (when available), Chia sẻ.
struct PlaceActionBar: View {
    let details: PlaceDetails
    let onDirections: () -> Void
    let onStart: () -> Void
    let onShare: () -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                // Primary: Đường đi
                Button(action: onDirections) {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.triangle.turn.up.right.diamond.fill")
                            .font(.system(size: 14, weight: .semibold))
                        Text("Đường đi")
                            .font(.system(size: 14.5, weight: .semibold))
                    }
                    .foregroundStyle(PlaceDetailTheme.brightTealText)
                    .padding(.horizontal, 16)
                    .frame(height: 38)
                    .background(Capsule(style: .continuous).fill(PlaceDetailTheme.brightTeal))
                }
                .buttonStyle(.plain)

                // Secondary primary: Bắt đầu
                Button(action: onStart) {
                    HStack(spacing: 6) {
                        Image(systemName: "location.north.fill")
                            .font(.system(size: 13, weight: .semibold))
                        Text("Bắt đầu")
                            .font(.system(size: 14.5, weight: .semibold))
                    }
                    .foregroundStyle(PlaceDetailTheme.darkTealText)
                    .padding(.horizontal, 16)
                    .frame(height: 38)
                    .background(Capsule(style: .continuous).fill(PlaceDetailTheme.darkTeal))
                }
                .buttonStyle(.plain)

                if let phone = details.phoneNumber,
                   let telURL = URL(string: "tel://\(phone.filter { $0.isNumber || $0 == "+" })") {
                    Link(destination: telURL) {
                        secondaryCapsule(icon: "phone.fill", title: "Gọi điện")
                    }
                }

                if let website = details.websiteURL {
                    Link(destination: website) {
                        secondaryCapsule(icon: "safari.fill", title: "Website")
                    }
                }

                Button(action: onShare) {
                    secondaryCapsule(icon: "square.and.arrow.up", title: "Chia sẻ")
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 16)
        }
    }

    private func secondaryCapsule(icon: String, title: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 13.5, weight: .semibold))
            Text(title)
                .font(.system(size: 14, weight: .semibold))
        }
        .foregroundStyle(MapSearchTheme.chipText)
        .padding(.horizontal, 14)
        .frame(height: 38)
        .background(Capsule(style: .continuous).fill(PlaceDetailTheme.iconButtonBackground))
    }
}

/// Real Apple Look Around preview (shown only when `MKLookAroundSceneRequest` returns a scene).
struct PlaceLookAroundPreview: View {
    let scene: MKLookAroundScene
    let onOpenFullscreen: () -> Void

    var body: some View {
        Button(action: onOpenFullscreen) {
            LookAroundPreview(initialScene: scene)
                .frame(height: 150)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(alignment: .bottomTrailing) {
                    HStack(spacing: 4) {
                        Image(systemName: "binoculars.fill")
                            .font(.system(size: 11, weight: .semibold))
                        Text("Look Around")
                            .font(.system(size: 11.5, weight: .semibold))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(Capsule(style: .continuous).fill(Color.black.opacity(0.65)))
                    .padding(10)
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Mở Xem phố toàn màn hình"))
    }
}

/// Photo gallery wrapper: public MapKit iOS 17 API does not expose business photos,
/// so this displays real Apple Look Around imagery when available, or stays completely hidden.
struct PlacePhotoGallery: View {
    let lookAroundScene: MKLookAroundScene?
    let onOpenLookAround: () -> Void

    var body: some View {
        if let scene = lookAroundScene {
            PlaceLookAroundPreview(scene: scene, onOpenFullscreen: onOpenLookAround)
        }
    }
}

/// Horizontal tab bar showing only tabs backed by real data.
struct PlaceDetailTabBar: View {
    let tabs: [PlaceDetailTab]
    @Binding var selectedTab: PlaceDetailTab

    var body: some View {
        HStack(spacing: 24) {
            ForEach(tabs) { tab in
                let active = selectedTab == tab
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        selectedTab = tab
                    }
                } label: {
                    VStack(spacing: 6) {
                        Text(tab.title)
                            .font(.system(size: 14.5, weight: active ? .semibold : .medium))
                            .foregroundStyle(active ? PlaceDetailTheme.brightTeal : MapSearchTheme.secondaryText)
                        Rectangle()
                            .fill(active ? PlaceDetailTheme.brightTeal : Color.clear)
                            .frame(height: 2.5)
                    }
                }
                .buttonStyle(.plain)
            }
            Spacer()
        }
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(MapSearchTheme.divider)
                .frame(height: 0.5)
        }
    }
}

/// Reusable information row with SF Symbol icon, label, value, and tap action.
struct PlaceInformationRow: View {
    let systemImage: String
    let title: String
    var value: String
    var trailingIcon: String = "chevron.right"
    var action: (() -> Void)? = nil

    var body: some View {
        Group {
            if let action {
                Button(action: action) {
                    rowContent
                }
                .buttonStyle(.plain)
            } else {
                rowContent
            }
        }
    }

    private var rowContent: some View {
        HStack(spacing: 12) {
            Image(systemName: systemImage)
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(PlaceDetailTheme.brightTeal)
                .frame(width: 24)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(MapSearchTheme.secondaryText)
                Text(value)
                    .font(.system(size: 14.5, weight: .medium))
                    .foregroundStyle(MapSearchTheme.chipText)
                    .lineLimit(3)
                    .multilineTextAlignment(.leading)
            }

            Spacer(minLength: 8)

            if action != nil {
                Image(systemName: trailingIcon)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(MapSearchTheme.secondaryText)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(PlaceDetailTheme.cardBackground)
        )
    }
}

/// Overview content populated exclusively from real Apple MapKit data.
struct PlaceOverviewView: View {
    let details: PlaceDetails
    let distanceText: String?
    let etaText: String?
    let lookAroundScene: MKLookAroundScene?
    let onOpenLookAround: () -> Void
    let onCopy: (String, String) -> Void

    var body: some View {
        VStack(spacing: 10) {
            if !details.address.isEmpty {
                PlaceInformationRow(
                    systemImage: "mappin.and.ellipse",
                    title: "Địa chỉ",
                    value: details.address,
                    trailingIcon: "doc.on.doc"
                ) {
                    onCopy(details.address, "Đã sao chép địa chỉ")
                }
            }

            if let category = details.categoryTitle {
                PlaceInformationRow(
                    systemImage: "tag.fill",
                    title: "Danh mục",
                    value: category
                )
            }

            if let phone = details.phoneNumber {
                let digits = phone.filter { $0.isNumber || $0 == "+" }
                PlaceInformationRow(
                    systemImage: "phone.fill",
                    title: "Số điện thoại",
                    value: phone,
                    trailingIcon: "arrow.up.right"
                ) {
                    if let url = URL(string: "tel://\(digits)") {
                        UIApplication.shared.open(url)
                    }
                }
            }

            if let website = details.websiteURL {
                PlaceInformationRow(
                    systemImage: "globe",
                    title: "Website",
                    value: website.host ?? website.absoluteString,
                    trailingIcon: "arrow.up.right"
                ) {
                    UIApplication.shared.open(website)
                }
            }

            if let distanceText {
                PlaceInformationRow(
                    systemImage: "ruler",
                    title: "Khoảng cách",
                    value: etaText.map { "\(distanceText) · \($0)" } ?? distanceText
                )
            }

            PlaceInformationRow(
                systemImage: "location.north.circle",
                title: "Tọa độ",
                value: details.formattedCoordinates,
                trailingIcon: "doc.on.doc"
            ) {
                onCopy(details.formattedCoordinates, "Đã sao chép tọa độ")
            }

            let plusCode = OpenLocationCode.encode(
                latitude: details.coordinate.latitude,
                longitude: details.coordinate.longitude,
                codeLength: 11
            )
            PlaceInformationRow(
                systemImage: "plus.app",
                title: "Plus Code",
                value: plusCode,
                trailingIcon: "doc.on.doc"
            ) {
                onCopy(plusCode, "Đã sao chép Plus Code")
            }

            if let mapItem = details.mapItem {
                PlaceInformationRow(
                    systemImage: "map.fill",
                    title: "Apple Maps",
                    value: "Xem trên Apple Maps",
                    trailingIcon: "arrow.up.right"
                ) {
                    mapItem.openInMaps()
                }
            }

            if let scene = lookAroundScene {
                PlaceLookAroundPreview(scene: scene, onOpenFullscreen: onOpenLookAround)
                    .padding(.top, 4)
            }
        }
    }
}

/// Placeholder wrapper retained for API completeness; only displays when real hours data exists.
struct PlaceOpeningHoursView: View {
    let timeZoneIdentifier: String?

    var body: some View {
        if let tz = timeZoneIdentifier {
            PlaceInformationRow(
                systemImage: "clock",
                title: "Múi giờ",
                value: tz
            )
        }
    }
}

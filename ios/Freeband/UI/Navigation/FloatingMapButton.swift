import SwiftUI
import UIKit

/// Dynamic surface color for standard dark floating map buttons (`#2C2D30` in Dark Mode).
extension MapLayersTheme {
    static let controlSurface = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(hex: 0x2C2D30) : UIColor(hex: 0xFFFFFF)
    })
    static let compassSouth = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(hex: 0xE5E7EB) : UIColor(hex: 0x6B7280)
    })
}

/// Reusable circular floating button (46pt) matching the map overlay design language.
struct FloatingMapButton<Content: View>: View {
    var background: Color = MapLayersTheme.controlSurface
    var size: CGFloat = 46
    var accessibilityLabel: String
    var action: () -> Void
    @ViewBuilder var content: () -> Content

    var body: some View {
        Button(action: action) {
            content()
                .frame(width: size, height: size)
                .background(
                    Circle()
                        .fill(background)
                        .shadow(color: MapSearchTheme.shadow, radius: 8, x: 0, y: 3)
                )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(accessibilityLabel))
    }
}

/// Floating circular compass button whose needle rotates with the real camera heading.
/// Tapping smoothly restores North-up (heading = 0°).
struct MapCompassButton: View {
    var heading: Double
    var action: () -> Void

    var body: some View {
        FloatingMapButton(
            background: MapLayersTheme.controlSurface,
            accessibilityLabel: "Xoay bản đồ về hướng Bắc",
            action: action
        ) {
            CompassNeedle()
                .rotationEffect(.degrees(-heading))
                .animation(.easeOut(duration: 0.12), value: heading)
        }
    }
}

/// Two-tone diamond compass needle: red North tip, light gray/white South tip.
private struct CompassNeedle: View {
    var body: some View {
        ZStack {
            // North tip (red)
            Triangle()
                .fill(Color(hex: 0xED4747))
                .frame(width: 11, height: 14)
                .offset(y: -7)
            // South tip (light gray / white)
            Triangle()
                .fill(MapLayersTheme.compassSouth)
                .frame(width: 11, height: 14)
                .rotationEffect(.degrees(180))
                .offset(y: 7)
        }
        .frame(width: 28, height: 28)
        .accessibilityHidden(true)
    }
}

private struct Triangle: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.midX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

/// Floating circular bookmark button (icon only, no text) that opens Saved Places.
struct SavedPlacesButton: View {
    let action: () -> Void

    var body: some View {
        FloatingMapButton(
            background: MapLayersTheme.controlSurface,
            accessibilityLabel: "Địa điểm đã lưu",
            action: action
        ) {
            Image(systemName: "bookmark")
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(MapSearchTheme.chipText)
        }
    }
}

/// Floating circular button that returns the map camera to the user's current GPS position.
struct RecenterLocationButton: View {
    let action: () -> Void

    var body: some View {
        FloatingMapButton(
            background: MapLayersTheme.controlSurface,
            accessibilityLabel: "Về vị trí hiện tại",
            action: action
        ) {
            Image(systemName: "location.fill")
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(MapSearchTheme.chipText)
        }
    }
}

/// Deep teal floating circular button directly below the Quick Category Chips to open Map Layers.
struct MapLayersButton: View {
    let action: () -> Void

    var body: some View {
        FloatingMapButton(
            background: MapLayersTheme.buttonFill,
            accessibilityLabel: "Loại bản đồ và lớp hiển thị",
            action: action
        ) {
            Image(systemName: "square.3.layers.3d")
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(Color.white)
        }
    }
}

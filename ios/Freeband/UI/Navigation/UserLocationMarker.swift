import CoreLocation
import SwiftUI

/// Google Maps-inspired user location marker:
/// - Solid blue dot (#4285F4) with white border and soft shadow (gray when stale)
/// - Isolated `UserHeadingConeView` leaf observing `NavigationHeadingManager` directly so
///   compass ticks NEVER re-render the Blue Dot, MapView, or Place Detail Sheet.
struct UserLocationMarker: View {
    var locationState: UserLocationState
    var headingManager: NavigationHeadingManager
    var cameraHeading: Double

    private var dotColor: Color {
        switch locationState {
        case .stale:
            return Color(hex: 0x9AA0A6)
        case .active, .lowAccuracy:
            return Color(hex: 0x4285F4)
        case .acquiring, .permissionDenied, .unavailable:
            return Color(hex: 0x4285F4).opacity(0.6)
        }
    }

    var body: some View {
        ZStack {
            if locationState == .active || locationState == .lowAccuracy {
                UserHeadingConeView(
                    headingManager: headingManager,
                    cameraHeading: cameraHeading
                )
            }

            // Blue location dot (20pt total with 2.5pt white border) — never rebuilt on heading ticks
            Circle()
                .fill(dotColor)
                .frame(width: 20, height: 20)
                .overlay(
                    Circle()
                        .strokeBorder(Color.white, lineWidth: 2.5)
                )
                .shadow(color: Color.black.opacity(0.32), radius: 4, x: 0, y: 2)
        }
        .frame(width: 104, height: 104)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(accessibilityDescription))
    }

    private var accessibilityDescription: String {
        switch locationState {
        case .active: return "Vị trí hiện tại của bạn"
        case .lowAccuracy: return "Vị trí hiện tại (độ chính xác thấp)"
        case .stale: return "Vị trí cuối cùng được biết"
        case .acquiring: return "Đang xác định vị trí"
        case .permissionDenied: return "Chưa cấp quyền vị trí"
        case .unavailable: return "Không thể xác định vị trí"
        }
    }
}

/// Leaf view that observes heading updates independently and renders a continuous unwrapped
/// relative angle (`deviceHeading - cameraHeading`) with zero double-smoothing and zero 360° spins.
private struct UserHeadingConeView: View {
    @ObservedObject var headingManager: NavigationHeadingManager
    var cameraHeading: Double

    /// Cone spread angle widens as heading accuracy worsens, clamped between 34° and 110°.
    private var coneSpreadDegrees: Double {
        let acc = headingManager.headingAccuracy
        guard acc >= 0 else { return 55 }
        return min(max(acc * 2.2, 34), 110)
    }

    /// Shortest-angle unwrapped relative heading compensated for camera rotation.
    /// No implicit SwiftUI `.animation` here because `NavigationHeadingManager` already applies
    /// continuous time-based exponential smoothing (avoiding double smoothing & wrap-around spins).
    private var relativeHeading: Double? {
        guard let deviceHeading = headingManager.unwrappedHeading,
              headingManager.headingAccuracy >= 0 else {
            return nil
        }
        return shortestAngleDelta(from: cameraHeading, to: deviceHeading)
    }

    var body: some View {
        if let angle = relativeHeading {
            HeadingConeShape(spreadDegrees: coneSpreadDegrees)
                .fill(
                    RadialGradient(
                        gradient: Gradient(colors: [
                            Color(hex: 0x2563EB).opacity(0.65),
                            Color(hex: 0x4285F4).opacity(0.28),
                            Color(hex: 0x4285F4).opacity(0.02)
                        ]),
                        center: .center,
                        startRadius: 6,
                        endRadius: 52
                    )
                )
                .frame(width: 104, height: 104)
                .rotationEffect(.degrees(angle))
                .allowsHitTesting(false)
        }
    }
}

/// Circular sector pointing straight up (North = 0° before rotation).
private struct HeadingConeShape: Shape {
    var spreadDegrees: Double

    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let radius = min(rect.width, rect.height) / 2
        let half = spreadDegrees / 2
        let startAngle = Angle.degrees(-90 - half)
        let endAngle = Angle.degrees(-90 + half)

        var path = Path()
        path.move(to: center)
        path.addArc(center: center, radius: radius, startAngle: startAngle, endAngle: endAngle, clockwise: false)
        path.closeSubpath()
        return path
    }
}

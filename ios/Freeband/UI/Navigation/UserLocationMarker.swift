import CoreLocation
import QuartzCore
import SwiftUI
import UIKit

/// Google Maps-inspired user location marker:
/// - Solid blue dot (#4285F4) with white border and soft shadow (gray when stale)
/// - UIKit + `CALayer` + `CADisplayLink` heading cone rendered at native screen refresh rate
///   (60 FPS on iPhone 11) with **zero SwiftUI body invalidations** on sensor/camera ticks.
struct UserLocationMarker: View {
    var locationState: UserLocationState
    var headingManager: NavigationHeadingManager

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
                HeadingConeRepresentable(headingManager: headingManager)
                    .frame(width: 104, height: 104)
                    .allowsHitTesting(false)
            }

            // Blue location dot (20pt total with 2.5pt white border) — stable, never rebuilt on heading ticks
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

/// Bridges `HeadingConeUIView` into SwiftUI.
/// Updates only via `NavigationHeadingManager.onStateChanged` → `CADisplayLink` → `CALayer.transform`.
private struct HeadingConeRepresentable: UIViewRepresentable {
    let headingManager: NavigationHeadingManager

    func makeUIView(context: Context) -> HeadingConeUIView {
        let view = HeadingConeUIView(frame: CGRect(x: 0, y: 0, width: 104, height: 104))
        view.attach(to: headingManager)
        return view
    }

    func updateUIView(_ uiView: HeadingConeUIView, context: Context) {
        uiView.attach(to: headingManager)
    }

    static func dismantleUIView(_ uiView: HeadingConeUIView, coordinator: ()) {
        uiView.detach()
    }
}

/// Pure UIKit + CoreAnimation heading cone driven by `CADisplayLink`.
/// - Zero SwiftUI body evaluations per frame
/// - Zero Path rebuilds per frame (only updates `coneLayer.transform`)
/// - Auto-pauses display link when settled (`|delta| < 0.08°`)
/// - Uses real `deltaTime` + `shortestAngleDelta` for crisp, lag-free, spin-free 60 FPS rotation
@MainActor
private final class HeadingConeUIView: UIView {
    private let coneLayer = CAGradientLayer()
    private let coneMask = CAShapeLayer()

    private weak var headingManager: NavigationHeadingManager?
    private var displayLink: CADisplayLink?

    private var targetRelativeHeading: Double?
    private var renderedRelativeHeading: Double?
    private var currentSpreadDegrees: Double = 55
    private var lastFrameTimestamp: CFTimeInterval?

    /// Time constant (seconds) for frame-rate-independent exponential smoothing.
    /// Smaller than SwiftUI smoothing so the cone responds crisply with minimal lag.
    private static let timeConstant: Double = 0.085
    private static let settleThresholdDegrees: Double = 0.08

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isUserInteractionEnabled = false
        setupLayers()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        coneLayer.frame = bounds
        coneMask.frame = bounds
        rebuildMaskPath(spreadDegrees: currentSpreadDegrees)
    }

    override func removeFromSuperview() {
        stopDisplayLink()
        super.removeFromSuperview()
    }

    func attach(to manager: NavigationHeadingManager) {
        guard headingManager !== manager else { return }
        headingManager = manager

        // Apply initial state immediately if available
        applyTarget(
            deviceHeading: manager.targetHeading,
            cameraHeading: manager.cameraHeading,
            accuracy: manager.headingAccuracy
        )

        manager.onStateChanged = { [weak self] target, camera, accuracy in
            self?.applyTarget(deviceHeading: target, cameraHeading: camera, accuracy: accuracy)
        }
    }

    func detach() {
        headingManager?.onStateChanged = nil
        headingManager = nil
        stopDisplayLink()
    }

    private func setupLayers() {
        coneLayer.type = .radial
        coneLayer.startPoint = CGPoint(x: 0.5, y: 0.5)
        coneLayer.endPoint = CGPoint(x: 1.0, y: 1.0)
        coneLayer.colors = [
            UIColor(hex: 0x2563EB, alpha: 0.65).cgColor,
            UIColor(hex: 0x4285F4, alpha: 0.28).cgColor,
            UIColor(hex: 0x4285F4, alpha: 0.02).cgColor
        ]
        coneLayer.locations = [0.08, 0.55, 1.0]
        coneLayer.frame = bounds
        coneLayer.isHidden = true
        coneLayer.mask = coneMask
        layer.addSublayer(coneLayer)

        rebuildMaskPath(spreadDegrees: currentSpreadDegrees)
    }

    private func rebuildMaskPath(spreadDegrees: Double) {
        let center = CGPoint(x: bounds.midX, y: bounds.midY)
        let radius = min(bounds.width, bounds.height) / 2
        guard radius > 0 else { return }

        let halfRad = (spreadDegrees / 2.0) * .pi / 180.0
        let path = UIBezierPath()
        path.move(to: center)
        // North is -pi/2 in UIKit coordinates
        path.addArc(
            withCenter: center,
            radius: radius,
            startAngle: -.pi / 2 - halfRad,
            endAngle: -.pi / 2 + halfRad,
            clockwise: true
        )
        path.close()
        coneMask.path = path.cgPath
    }

    private func applyTarget(
        deviceHeading: Double?,
        cameraHeading: Double,
        accuracy: CLLocationDirection
    ) {
        guard let deviceHeading, accuracy >= 0 else {
            targetRelativeHeading = nil
            renderedRelativeHeading = nil
            coneLayer.isHidden = true
            stopDisplayLink()
            return
        }

        // Update spread angle only when it meaningfully changes (> 3°)
        let desiredSpread = min(max(accuracy * 2.2, 34), 110)
        if abs(desiredSpread - currentSpreadDegrees) > 3 {
            currentSpreadDegrees = desiredSpread
            rebuildMaskPath(spreadDegrees: desiredSpread)
        }

        coneLayer.isHidden = false
        let rawRelative = shortestAngleDelta(from: cameraHeading, to: deviceHeading)

        if let current = renderedRelativeHeading {
            // Keep target continuous & unwrapped relative to current rendered angle
            targetRelativeHeading = current + shortestAngleDelta(from: current, to: rawRelative)
            ensureDisplayLinkRunning()
        } else {
            // First valid heading snaps immediately without startup spin
            renderedRelativeHeading = rawRelative
            targetRelativeHeading = rawRelative
            setConeRotation(degrees: rawRelative)
        }
    }

    private func ensureDisplayLinkRunning() {
        if let link = displayLink {
            if link.isPaused {
                lastFrameTimestamp = nil
                link.isPaused = false
            }
            return
        }
        let link = CADisplayLink(target: self, selector: #selector(handleDisplayFrame(_:)))
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    private func stopDisplayLink() {
        displayLink?.invalidate()
        displayLink = nil
        lastFrameTimestamp = nil
    }

    @objc private func handleDisplayFrame(_ link: CADisplayLink) {
        guard let target = targetRelativeHeading,
              let current = renderedRelativeHeading else {
            stopDisplayLink()
            return
        }

        let dt: CFTimeInterval
        if let last = lastFrameTimestamp {
            dt = min(max(link.timestamp - last, 1.0 / 120.0), 0.1)
        } else {
            dt = 1.0 / 60.0
        }
        lastFrameTimestamp = link.timestamp

        let delta = shortestAngleDelta(from: current, to: target)
        if abs(delta) < Self.settleThresholdDegrees {
            renderedRelativeHeading = target
            setConeRotation(degrees: target)
            link.isPaused = true
            lastFrameTimestamp = nil
            return
        }

        let alpha = 1.0 - exp(-dt / Self.timeConstant)
        let next = current + alpha * delta
        renderedRelativeHeading = next
        setConeRotation(degrees: next)
    }

    private func setConeRotation(degrees: Double) {
        let radians = CGFloat(degrees * .pi / 180.0)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        coneLayer.transform = CATransform3DMakeRotation(radians, 0, 0, 1)
        CATransaction.commit()
    }
}

import CoreLocation
import QuartzCore
import SwiftUI
import UIKit

/// Google Maps-inspired user location marker:
/// - Solid blue dot (#4285F4) with white border and soft shadow (gray when stale)
/// - Pre-rendered `UIImage` heading cone inside `UIView` driven by `CADisplayLink`
///   rotating `layer.transform` with **zero offscreen mask compositing** and
///   **zero SwiftUI body invalidations** on sensor/camera ticks.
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

            // Blue location dot (20pt total with 2.5pt white border)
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

/// Pure GPU-textured `UIImageView` heading cone driven by `CADisplayLink`.
/// Eliminates the `CAGradientLayer` + `CAShapeLayer` offscreen mask pass per frame.
@MainActor
private final class HeadingConeUIView: UIView {
    private let coneImageView = UIImageView()

    private weak var headingManager: NavigationHeadingManager?
    private var displayLink: CADisplayLink?

    private var targetRelativeHeading: Double?
    private var renderedRelativeHeading: Double?
    private var currentSpreadBucket: Int = 55
    private var lastFrameTimestamp: CFTimeInterval?

    private static let timeConstant: Double = 0.085
    private static let settleThresholdDegrees: Double = 0.08
    private static let coneSize = CGSize(width: 104, height: 104)

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isUserInteractionEnabled = false

        coneImageView.frame = CGRect(origin: .zero, size: Self.coneSize)
        coneImageView.contentMode = .scaleAspectFit
        coneImageView.isHidden = true
        coneImageView.image = Self.renderConeImage(spreadDegrees: Double(currentSpreadBucket))
        addSubview(coneImageView)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        coneImageView.center = CGPoint(x: bounds.midX, y: bounds.midY)
    }

    override func removeFromSuperview() {
        stopDisplayLink()
        super.removeFromSuperview()
    }

    func attach(to manager: NavigationHeadingManager) {
        guard headingManager !== manager else { return }
        headingManager = manager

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

    private func applyTarget(
        deviceHeading: Double?,
        cameraHeading: Double,
        accuracy: CLLocationDirection
    ) {
        guard let deviceHeading, accuracy >= 0 else {
            targetRelativeHeading = nil
            renderedRelativeHeading = nil
            coneImageView.isHidden = true
            stopDisplayLink()
            return
        }

        // Quantize spread to 10° buckets so we rarely re-render the cached cone bitmap
        let rawSpread = min(max(accuracy * 2.2, 34), 110)
        let bucket = Int((rawSpread / 10.0).rounded()) * 10
        if bucket != currentSpreadBucket {
            currentSpreadBucket = bucket
            coneImageView.image = Self.renderConeImage(spreadDegrees: Double(bucket))
        }

        coneImageView.isHidden = false
        let rawRelative = shortestAngleDelta(from: cameraHeading, to: deviceHeading)

        if let current = renderedRelativeHeading {
            targetRelativeHeading = current + shortestAngleDelta(from: current, to: rawRelative)
            ensureDisplayLinkRunning()
        } else {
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
        coneImageView.layer.transform = CATransform3DMakeRotation(radians, 0, 0, 1)
        CATransaction.commit()
    }

    /// Pre-renders the radial-gradient sector ONCE into a bitmap (`UIImage`).
    private static func renderConeImage(spreadDegrees: Double) -> UIImage {
        let renderer = UIGraphicsImageRenderer(size: coneSize)
        return renderer.image { ctx in
            let cg = ctx.cgContext
            let center = CGPoint(x: coneSize.width / 2, y: coneSize.height / 2)
            let radius = min(coneSize.width, coneSize.height) / 2
            let halfRad = (spreadDegrees / 2.0) * .pi / 180.0

            cg.move(to: center)
            cg.addArc(
                center: center,
                radius: radius,
                startAngle: -.pi / 2 - halfRad,
                endAngle: -.pi / 2 + halfRad,
                clockwise: false
            )
            cg.closePath()
            cg.clip()

            let colors = [
                UIColor(hex: 0x2563EB, alpha: 0.65).cgColor,
                UIColor(hex: 0x4285F4, alpha: 0.28).cgColor,
                UIColor(hex: 0x4285F4, alpha: 0.02).cgColor
            ] as CFArray
            let locations: [CGFloat] = [0.12, 0.55, 1.0]
            let colorSpace = CGColorSpaceCreateDeviceRGB()
            if let gradient = CGGradient(colorsSpace: colorSpace, colors: colors, locations: locations) {
                cg.drawRadialGradient(
                    gradient,
                    startCenter: center,
                    startRadius: 4,
                    endCenter: center,
                    endRadius: radius,
                    options: []
                )
            }
        }
    }
}

import CoreLocation
import Foundation
import SwiftUI

/// Configurable watch notification density for Redmi Watch 5 Active turn-by-turn alerts.
enum WatchAlertVerbosity: String, CaseIterable, Identifiable {
    case minimal
    case standard
    case detailed

    var id: String { rawValue }

    var title: String {
        switch self {
        case .minimal: return "Minimal"
        case .standard: return "Standard"
        case .detailed: return "Detailed"
        }
    }

    var subtitle: String {
        switch self {
        case .minimal: return "1 thông báo (50m)"
        case .standard: return "2 thông báo (200m, 50m)"
        case .detailed: return "Tối đa 4 (200m, 100m, 50m, 20m)"
        }
    }

    /// Distance milestones in meters, ordered from farthest to closest.
    var milestonesMeters: [CLLocationDistance] {
        switch self {
        case .minimal: return [50]
        case .standard: return [200, 50]
        case .detailed: return [200, 100, 50, 20]
        }
    }
}

/// Lifecycle state for each maneuver's smartwatch notifications.
enum ManeuverAlertLifecycle: String, Codable, Equatable {
    case pending = "PENDING"
    case earlyAlertSent = "EARLY_ALERT_SENT"
    case nearAlertSent = "NEAR_ALERT_SENT"
    case completed = "COMPLETED"
}

/// Output formatted for Redmi Watch 5 Active:
/// Three crisp lines: Distance / Emoji + Action / Street name (if provided by MapKit).
struct WatchAlertMessage: Equatable {
    let key: String
    let title: String // Line 1: e.g. "50m"
    let body: String  // Line 2 & 3: e.g. "➡️ Rẽ phải\nHuỳnh Văn Bánh"
}

struct WatchAlertCandidate: Equatable {
    let sessionID: UUID
    let routeRevisionID: Int
    let stepIndex: Int
    let milestoneMeters: Int
    let stage: ManeuverAlertLifecycle
    let message: WatchAlertMessage

    var identityKey: String {
        "\(sessionID.uuidString)-rev\(routeRevisionID)-step\(stepIndex)-m\(milestoneMeters)-\(stage.rawValue)"
    }
}

enum WatchNotificationFormatter {
    static var currentArrowStyle: NavigationArrowStyle {
        let raw = UserDefaults.standard.string(forKey: NavigationArrowStyle.storageKey)
        return raw.flatMap(NavigationArrowStyle.init(rawValue:)) ?? .unicode
    }

    static func formatTurn(
        key: String,
        distanceMeters: CLLocationDistance,
        rawInstruction: String,
        style: NavigationArrowStyle = currentArrowStyle
    ) -> WatchAlertMessage {
        let distanceLine = formatWatchDistance(distanceMeters)
        let parsed = parseInstruction(rawInstruction, style: style)
        let actionLine = parsed.symbol.isEmpty ? parsed.action : "\(parsed.symbol) \(parsed.action)"
        let cleanStreet = NavigationArrowRegistry.truncateUTF8PreservingGraphemes(
            parsed.street.trimmingCharacters(in: .whitespacesAndNewlines),
            maxUTF8Bytes: 72
        )

        let body: String
        if !cleanStreet.isEmpty {
            body = "\(actionLine)\n\(cleanStreet)"
        } else {
            body = actionLine
        }
        return WatchAlertMessage(key: key, title: distanceLine, body: body)
    }

    static func formatPreviewOrTest(
        distanceMeters: CLLocationDistance = 50,
        maneuver: NavigationManeuverKind,
        style: NavigationArrowStyle,
        overrides: [String: ManeuverGlyphConfiguration] = NavigationArrowRegistry.loadOverrides(),
        street: String? = nil,
        symbolOverride: String? = nil
    ) -> WatchAlertMessage {
        let distanceLine = formatWatchDistance(distanceMeters)
        let symbol = symbolOverride ?? NavigationArrowRegistry.resolvedSymbol(
            for: maneuver,
            globalStyle: style,
            overrides: overrides
        )
        let actionLine = symbol.isEmpty ? maneuver.vietnameseInstruction : "\(symbol) \(maneuver.vietnameseInstruction)"
        let rawStreet = (street ?? maneuver.sampleStreet).trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanStreet = NavigationArrowRegistry.truncateUTF8PreservingGraphemes(rawStreet, maxUTF8Bytes: 72)
        let body = cleanStreet.isEmpty ? actionLine : "\(actionLine)\n\(cleanStreet)"
        return WatchAlertMessage(key: "test-\(style.rawValue)-\(maneuver.rawValue)", title: distanceLine, body: body)
    }

    static func formatEvent(key: String, line1: String, line2: String, line3: String = "") -> WatchAlertMessage {
        let title = line1.trimmingCharacters(in: .whitespacesAndNewlines)
        let l2 = line2.trimmingCharacters(in: .whitespacesAndNewlines)
        let l3 = line3.trimmingCharacters(in: .whitespacesAndNewlines)
        let body = l3.isEmpty ? l2 : "\(l2)\n\(l3)"
        return WatchAlertMessage(key: key, title: title, body: body)
    }

    static func formatWatchDistance(_ meters: CLLocationDistance) -> String {
        let clamped = max(meters, 0)
        if clamped >= 1000 {
            return String(format: "%.1fkm", clamped / 1000.0)
        }
        let rounded: Int
        if clamped < 30 {
            rounded = max(5, Int((clamped / 5.0).rounded()) * 5)
        } else {
            rounded = Int((clamped / 10.0).rounded()) * 10
        }
        return "\(rounded)m"
    }

    /// Parses MapKit English or Vietnamese instructions into arrow symbol + short action + optional street name.
    static func parseInstruction(
        _ raw: String,
        style: NavigationArrowStyle = currentArrowStyle
    ) -> (symbol: String, action: String, street: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return (NavigationArrowRegistry.symbol(for: .straight, style: style), "Đi thẳng", "")
        }

        let lower = trimmed.lowercased()
        let kind: NavigationManeuverKind?
        let action: String
        if lower.contains("u-turn right") || lower.contains("quay đầu phải") {
            kind = .uTurnRight
            action = "Quay đầu phải"
        } else if lower.contains("u-turn left") || lower.contains("quay đầu trái") {
            kind = .uTurnLeft
            action = "Quay đầu trái"
        } else if lower.contains("u-turn") || lower.contains("quay đầu") {
            kind = .uTurnLeft
            action = "Quay đầu"
        } else if lower.contains("sharp left") || lower.contains("rẽ gắt trái") {
            kind = .left
            action = "Rẽ gắt trái"
        } else if lower.contains("sharp right") || lower.contains("rẽ gắt phải") {
            kind = .right
            action = "Rẽ gắt phải"
        } else if lower.contains("slight left") || lower.contains("chếch trái") {
            kind = .slightLeft
            action = "Chếch trái"
        } else if lower.contains("slight right") || lower.contains("chếch phải") {
            kind = .slightRight
            action = "Chếch phải"
        } else if lower.contains("keep left") || lower.contains("giữ bên trái") {
            kind = .slightLeft
            action = "Giữ trái"
        } else if lower.contains("keep right") || lower.contains("giữ bên phải") {
            kind = .slightRight
            action = "Giữ phải"
        } else if lower.contains("turn left") || lower.contains("rẽ trái") {
            kind = .left
            action = "Rẽ trái"
        } else if lower.contains("turn right") || lower.contains("rẽ phải") {
            kind = .right
            action = "Rẽ phải"
        } else if (lower.contains("roundabout") || lower.contains("vòng xoay") || lower.contains("bùng binh") || lower.contains("vòng xuyến")) &&
                    (lower.contains("exit") || lower.contains("lối ra")) {
            kind = .roundaboutExit
            if let exitNum = extractExitNumber(from: lower) {
                action = "Ra lối ra số \(exitNum)"
            } else {
                action = "Ra lối ra"
            }
        } else if lower.contains("roundabout") || lower.contains("vòng xoay") || lower.contains("bùng binh") || lower.contains("vòng xuyến") {
            kind = .roundabout
            action = "Vào vòng xoay"
        } else if lower.contains("arrive") || lower.contains("destination") || lower.contains("đến nơi") || lower.contains("điểm đến") {
            kind = .arrival
            action = "Đến nơi"
        } else if lower.contains("merge") || lower.contains("nhập làn") {
            kind = .slightRight
            action = "Nhập làn"
        } else if lower.contains("continue") || lower.contains("proceed") || lower.contains("đi thẳng") || lower.contains("tiếp tục") {
            kind = .straight
            action = "Đi thẳng"
        } else {
            // Ambiguous / unknown maneuver: neutral text fallback, never invent a direction
            kind = nil
            action = trimmed
        }

        let symbol = kind.map { NavigationArrowRegistry.resolvedSymbol(for: $0, globalStyle: style) } ?? ""
        let separators = [" onto ", " vào ", " theo ", " on ", " toward ", " hướng về "]
        for sep in separators {
            if let range = lower.range(of: sep) {
                let streetPart = String(trimmed[range.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
                if !streetPart.isEmpty {
                    return (symbol, action, streetPart)
                }
            }
        }

        return (symbol, action, "")
    }

    private static func extractExitNumber(from lower: String) -> Int? {
        let pattern = #"(?:exit|lối ra(?:\s*số)?)\s*(\d+)|(\d+)(?:st|nd|rd|th)?\s+exit"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let range = NSRange(lower.startIndex..., in: lower)
        guard let match = regex.firstMatch(in: lower, range: range) else { return nil }
        for idx in 1..<match.numberOfRanges {
            let r = match.range(at: idx)
            if r.location != NSNotFound, let swiftRange = Range(r, in: lower) {
                return Int(lower[swiftRange])
            }
        }
        return nil
    }
}

/// Speed-compensated, state-machine-driven turn alert scheduler for Redmi Watch 5 Active.
@MainActor
final class WatchNavigationAlertEngine: ObservableObject {
    @AppStorage("freeband.watch.alertVerbosity") private var storedVerbosity: String = WatchAlertVerbosity.standard.rawValue
    /// Initial assumed delivery latency in seconds (tunable after measuring on real Redmi Watch 5 Active).
    @AppStorage("freeband.watch.latencySeconds") var estimatedLatencySeconds: Double = 3.0 {
        willSet { objectWillChange.send() }
    }

    private(set) var sessionID = UUID()
    private(set) var routeRevisionID: Int = 0
    private var maneuverStates: [Int: ManeuverAlertLifecycle] = [:]
    private var dispatchedMilestoneKeys: Set<String> = []
    private static let maxLeadCompensationMeters: CLLocationDistance = 150

    var verbosity: WatchAlertVerbosity {
        get { WatchAlertVerbosity(rawValue: storedVerbosity) ?? .standard }
        set {
            guard newValue.rawValue != storedVerbosity else { return }
            objectWillChange.send()
            storedVerbosity = newValue.rawValue
        }
    }

    func startNewSession() {
        sessionID = UUID()
        routeRevisionID = 0
        maneuverStates.removeAll()
        dispatchedMilestoneKeys.removeAll()
    }

    func resetForReroute() {
        routeRevisionID += 1
        maneuverStates.removeAll()
        dispatchedMilestoneKeys.removeAll()
    }

    func reset() {
        maneuverStates.removeAll()
        dispatchedMilestoneKeys.removeAll()
    }

    func markManeuverCompleted(stepIndex: Int) {
        maneuverStates[stepIndex] = .completed
    }

    func state(for stepIndex: Int) -> ManeuverAlertLifecycle {
        maneuverStates[stepIndex] ?? .pending
    }

    /// Evaluates whether the current maneuver crossed a speed-compensated milestone threshold.
    /// Returns a candidate WITHOUT marking it dispatched; call `confirmDispatched(_:)` once BLE send starts.
    func evaluateTurn(
        stepIndex: Int,
        rawInstruction: String,
        distanceMeters: CLLocationDistance,
        speedMetersPerSecond: CLLocationSpeed
    ) -> (candidate: WatchAlertCandidate?, suppressedReason: AlertSuppressionReason?) {
        let currentState = maneuverStates[stepIndex] ?? .pending
        if currentState == .completed {
            return (nil, .maneuverCompleted)
        }

        let validSpeed = speedMetersPerSecond >= 0.5 ? min(speedMetersPerSecond, 35.0) : 0
        let leadMeters = min(validSpeed * max(estimatedLatencySeconds, 0), Self.maxLeadCompensationMeters)

        // Check from closest milestone outward so threshold skips fire the most urgent stage
        let ordered = verbosity.milestonesMeters.sorted(by: <)
        let nearThreshold = ordered.first ?? 50

        for milestone in ordered {
            let stage: ManeuverAlertLifecycle = milestone <= nearThreshold ? .nearAlertSent : .earlyAlertSent
            let identity = "\(sessionID.uuidString)-rev\(routeRevisionID)-step\(stepIndex)-m\(Int(milestone))-\(stage.rawValue)"

            if dispatchedMilestoneKeys.contains(identity) {
                continue
            }

            let effectiveTrigger = milestone + leadMeters
            if distanceMeters <= effectiveTrigger {
                let message = WatchNotificationFormatter.formatTurn(
                    key: identity,
                    distanceMeters: distanceMeters,
                    rawInstruction: rawInstruction
                )
                let candidate = WatchAlertCandidate(
                    sessionID: sessionID,
                    routeRevisionID: routeRevisionID,
                    stepIndex: stepIndex,
                    milestoneMeters: Int(milestone),
                    stage: stage,
                    message: message
                )
                return (candidate, nil)
            }
        }

        return (nil, nil)
    }

    /// Marks the candidate (and any farther milestones for the same step) as dispatched after BLE handoff.
    func confirmDispatched(_ candidate: WatchAlertCandidate) {
        guard candidate.sessionID == sessionID,
              candidate.routeRevisionID == routeRevisionID else {
            return
        }
        dispatchedMilestoneKeys.insert(candidate.identityKey)
        let ordered = verbosity.milestonesMeters.sorted(by: <)
        let nearThreshold = ordered.first ?? 50
        for farther in ordered where Int(farther) > candidate.milestoneMeters {
            let fartherStage: ManeuverAlertLifecycle = farther <= nearThreshold ? .nearAlertSent : .earlyAlertSent
            let fartherKey = "\(sessionID.uuidString)-rev\(routeRevisionID)-step\(candidate.stepIndex)-m\(Int(farther))-\(fartherStage.rawValue)"
            dispatchedMilestoneKeys.insert(fartherKey)
        }
        if maneuverStates[candidate.stepIndex] != .completed {
            maneuverStates[candidate.stepIndex] = candidate.stage
        }
    }
}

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

/// Output formatted strictly for Redmi Watch 5 Active (`thietkethongbao.svg`):
/// - No emoji, no Unicode arrows, no custom symbols (which render as boxes on watch).
/// - Three crisp plain-text lines: Distance / Action / Street name.
struct WatchAlertMessage: Equatable {
    let key: String
    let title: String // Line 1: e.g. "50m"
    let body: String  // Line 2 & 3: e.g. "Rẽ phải\nHuỳnh Văn Bánh"
}

enum WatchNotificationFormatter {
    static func formatTurn(
        key: String,
        distanceMeters: CLLocationDistance,
        rawInstruction: String
    ) -> WatchAlertMessage {
        let distanceLine = formatWatchDistance(distanceMeters)
        let parsed = parseInstruction(rawInstruction)
        let cleanAction = sanitizeForWatch(parsed.action)
        let cleanStreet = sanitizeForWatch(parsed.street)

        let body: String
        if !cleanStreet.isEmpty {
            body = "\(cleanAction)\n\(cleanStreet)"
        } else {
            body = cleanAction
        }
        return WatchAlertMessage(key: key, title: distanceLine, body: body)
    }

    static func formatEvent(key: String, line1: String, line2: String, line3: String = "") -> WatchAlertMessage {
        let title = sanitizeForWatch(line1)
        let l2 = sanitizeForWatch(line2)
        let l3 = sanitizeForWatch(line3)
        let body = l3.isEmpty ? l2 : "\(l2)\n\(l3)"
        return WatchAlertMessage(key: key, title: title, body: body)
    }

    static func formatWatchDistance(_ meters: CLLocationDistance) -> String {
        let clamped = max(meters, 0)
        if clamped >= 1000 {
            return String(format: "%.1fkm", clamped / 1000.0)
        }
        // Round nicely to nearest 5m below 100m or nearest 10m above
        let rounded: Int
        if clamped < 30 {
            rounded = max(5, Int((clamped / 5.0).rounded()) * 5)
        } else {
            rounded = Int((clamped / 10.0).rounded()) * 10
        }
        return "\(rounded)m"
    }

    /// Parses MapKit English or Vietnamese instructions into short watch-friendly action + street name.
    static func parseInstruction(_ raw: String) -> (action: String, street: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return ("Đi thẳng", "") }

        let lower = trimmed.lowercased()
        let action: String
        if lower.contains("u-turn") || lower.contains("quay đầu") {
            action = "Quay đầu"
        } else if lower.contains("sharp left") || lower.contains("rẽ gắt trái") {
            action = "Rẽ gắt trái"
        } else if lower.contains("sharp right") || lower.contains("rẽ gắt phải") {
            action = "Rẽ gắt phải"
        } else if lower.contains("slight left") || lower.contains("chếch trái") {
            action = "Chếch trái"
        } else if lower.contains("slight right") || lower.contains("chếch phải") {
            action = "Chếch phải"
        } else if lower.contains("keep left") || lower.contains("giữ bên trái") {
            action = "Giữ trái"
        } else if lower.contains("keep right") || lower.contains("giữ bên phải") {
            action = "Giữ phải"
        } else if lower.contains("turn left") || lower.contains("rẽ trái") {
            action = "Rẽ trái"
        } else if lower.contains("turn right") || lower.contains("rẽ phải") {
            action = "Rẽ phải"
        } else if lower.contains("roundabout") || lower.contains("vòng xoay") || lower.contains("bùng binh") {
            action = "Vào vòng xoay"
        } else if lower.contains("arrive") || lower.contains("destination") || lower.contains("đến nơi") || lower.contains("điểm đến") {
            action = "Đến nơi"
        } else if lower.contains("merge") || lower.contains("nhập làn") {
            action = "Nhập làn"
        } else if lower.contains("continue") || lower.contains("proceed") || lower.contains("đi thẳng") || lower.contains("tiếp tục") {
            action = "Đi thẳng"
        } else {
            action = trimmed
        }

        // Extract street name after common separators ("onto", "on", "vào", "theo")
        let separators = [" onto ", " vào ", " theo ", " on ", " toward ", " hướng về "]
        for sep in separators {
            if let range = lower.range(of: sep) {
                let streetPart = String(trimmed[range.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
                if !streetPart.isEmpty {
                    return (action, streetPart)
                }
            }
        }

        return (action, "")
    }

    /// Strips emoji, Unicode arrows, and unsupported pictographs that render as square boxes on Redmi Watch 5 Active.
    static func sanitizeForWatch(_ text: String) -> String {
        let filtered = text.unicodeScalars.filter { scalar in
            // Reject emoji presentation, variation selectors, ZWJ, and arrow/symbol blocks
            if scalar.properties.isEmojiPresentation || scalar.properties.isEmojiModifier {
                return false
            }
            let v = scalar.value
            if (0x2190...0x21FF).contains(v) { return false } // Arrows
            if (0x2300...0x23FF).contains(v) { return false } // Misc technical
            if (0x25A0...0x27BF).contains(v) { return false } // Shapes / Dingbats
            if (0x2900...0x2BFF).contains(v) { return false } // Supplemental arrows/symbols
            if (0xFE00...0xFE0F).contains(v) { return false } // Variation selectors
            if v == 0x200D { return false }                   // Zero-width joiner
            if (0x1F000...0x1FAFF).contains(v) { return false } // Emoji & pictographs
            return true
        }
        return String(String.UnicodeScalarView(filtered))
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }
}

/// Speed-compensated, deduplicated turn alert scheduler for Redmi Watch 5 Active.
/// Reuses existing `NavigationCoordinator` GPS progress and `AppModel.notify`.
@MainActor
final class WatchNavigationAlertEngine: ObservableObject {
    @AppStorage("freeband.watch.alertVerbosity") private var storedVerbosity: String = WatchAlertVerbosity.standard.rawValue
    /// Initial assumed delivery latency in seconds (tunable after measuring on real Redmi Watch 5 Active).
    @AppStorage("freeband.watch.latencySeconds") var estimatedLatencySeconds: Double = 3.0 {
        willSet { objectWillChange.send() }
    }

    private var firedMilestoneKeys: Set<String> = []
    private static let maxLeadCompensationMeters: CLLocationDistance = 150

    var verbosity: WatchAlertVerbosity {
        get { WatchAlertVerbosity(rawValue: storedVerbosity) ?? .standard }
        set {
            guard newValue.rawValue != storedVerbosity else { return }
            objectWillChange.send()
            storedVerbosity = newValue.rawValue
        }
    }

    func reset() {
        firedMilestoneKeys.removeAll()
    }

    /// Evaluates whether a speed-compensated distance milestone should trigger a watch notification.
    /// Guarantees each `(stepIndex, milestone)` fires at most once.
    func evaluateTurn(
        stepIndex: Int,
        rawInstruction: String,
        distanceMeters: CLLocationDistance,
        speedMetersPerSecond: CLLocationSpeed
    ) -> WatchAlertMessage? {
        let validSpeed = speedMetersPerSecond >= 0.5 ? min(speedMetersPerSecond, 35.0) : 0
        let leadMeters = min(validSpeed * max(estimatedLatencySeconds, 0), Self.maxLeadCompensationMeters)

        // Check from closest milestone outward so if speed jumps across two thresholds we fire the most urgent one
        let ordered = verbosity.milestonesMeters.sorted(by: <)
        for milestone in ordered {
            let key = "step-\(stepIndex)-m\(Int(milestone))"
            if firedMilestoneKeys.contains(key) { continue }

            let effectiveTrigger = milestone + leadMeters
            if distanceMeters <= effectiveTrigger {
                firedMilestoneKeys.insert(key)
                // Mark any farther milestones for the same step as consumed to avoid delayed spam
                for farther in ordered where farther > milestone {
                    firedMilestoneKeys.insert("step-\(stepIndex)-m\(Int(farther))")
                }

                #if DEBUG
                print(String(
                    format: "[WATCH ALERT] step=%d milestone=%.0fm dist=%.1fm speed=%.1fm/s lead=%.1fm trigger=%.1fm",
                    stepIndex, milestone, distanceMeters, validSpeed, leadMeters, effectiveTrigger
                ))
                #endif

                return WatchNotificationFormatter.formatTurn(
                    key: key,
                    distanceMeters: distanceMeters,
                    rawInstruction: rawInstruction
                )
            }
        }
        return nil
    }
}

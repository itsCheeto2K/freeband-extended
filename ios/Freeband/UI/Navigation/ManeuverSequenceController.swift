import CoreLocation
import Foundation

/// Lightweight, dependency-free maneuver anchor used by both `NavigationCoordinator`
/// and production Swift CI tests.
struct ActionableManeuverAnchor: Equatable {
    let stepIndex: Int
    let startAlongRoute: CLLocationDistance
    let endAlongRoute: CLLocationDistance
    let triggerAlongRoute: CLLocationDistance
    let rawInstruction: String
}

struct ManeuverStepEvent: Equatable {
    let kind: String // "STEP_ADVANCE" or "MISSED_MANEUVER"
    let stepIndex: Int
    let alongRoute: CLLocationDistance
    let tolerance: CLLocationDistance
    let reason: String
}

/// Enforces the strict sequential maneuver invariant:
/// - The active maneuver is always the earliest actionable maneuver not reliably completed.
/// - Short segments (5m–30m) are never skipped merely because a later maneuver is within threshold.
/// - Compound previews and lookahead are read-only and never advance or consume future steps.
struct ManeuverSequenceController {
    private(set) var anchors: [ActionableManeuverAnchor] = []
    private(set) var activeIndex: Int = 0
    private var mediumPassStreak: Int = 0
    private var lastConfirmedStep: Int = -1

    static let maxPassMarginMeters: CLLocationDistance = 15.0
    static let minPassMarginMeters: CLLocationDistance = 3.0

    mutating func configure(anchors: [ActionableManeuverAnchor]) {
        self.anchors = anchors
        self.mediumPassStreak = 0
        self.lastConfirmedStep = -1
        if anchors.count > 1, Self.isNonTurnDeparture(anchors[0].rawInstruction) {
            self.activeIndex = 1
        } else {
            self.activeIndex = 0
        }
    }

    var activeAnchor: ActionableManeuverAnchor? {
        guard anchors.indices.contains(activeIndex) else { return nil }
        return anchors[activeIndex]
    }

    var nextAnchor: ActionableManeuverAnchor? {
        let idx = activeIndex + 1
        guard anchors.indices.contains(idx) else { return nil }
        return anchors[idx]
    }

    func gapToNextMeters(from index: Int) -> CLLocationDistance {
        guard anchors.indices.contains(index), anchors.indices.contains(index + 1) else {
            return .greatestFiniteMagnitude
        }
        return max(0, anchors[index + 1].triggerAlongRoute - anchors[index].triggerAlongRoute)
    }

    func completionTolerance(for index: Int) -> CLLocationDistance {
        let gap = gapToNextMeters(from: index)
        if !gap.isFinite { return Self.maxPassMarginMeters }
        return min(Self.maxPassMarginMeters, max(Self.minPassMarginMeters, gap * 0.45))
    }

    /// Evaluates along-route progress against the current active maneuver ONLY in chronological order.
    /// Returns completed/missed events without skipping short segments prematurely.
    mutating func advance(
        distanceAlongRoute: CLLocationDistance,
        confidence: RouteMatchConfidence
    ) -> [ManeuverStepEvent] {
        guard confidence != .low, !anchors.isEmpty else {
            mediumPassStreak = 0
            return []
        }

        var events: [ManeuverStepEvent] = []
        while activeIndex + 1 < anchors.count {
            let current = anchors[activeIndex]
            let tol = completionTolerance(for: activeIndex)
            let passed = distanceAlongRoute >= current.triggerAlongRoute + tol
            guard passed else {
                mediumPassStreak = 0
                break
            }

            // Guard against a single medium-confidence intersection drift spike consuming a turn
            if confidence == .medium {
                mediumPassStreak += 1
                if mediumPassStreak < 2 {
                    break
                }
            }

            mediumPassStreak = 0
            let completedIdx = activeIndex
            let nextIdx = activeIndex + 1

            // Check if a large GPS jump also already cleared the subsequent maneuver
            let nextTol = completionTolerance(for: nextIdx)
            let nextAlsoPassed = (nextIdx + 1 < anchors.count) &&
                (distanceAlongRoute >= anchors[nextIdx].triggerAlongRoute + nextTol) &&
                confidence == .high

            let reason = nextAlsoPassed ? "HIGH_CONF_MULTI_BOUNDARY_PASS" : "ALONG_ROUTE_PASSED"
            events.append(
                ManeuverStepEvent(
                    kind: "STEP_ADVANCE",
                    stepIndex: completedIdx,
                    alongRoute: distanceAlongRoute,
                    tolerance: tol,
                    reason: reason
                )
            )
            lastConfirmedStep = completedIdx
            activeIndex = nextIdx

            if nextAlsoPassed {
                events.append(
                    ManeuverStepEvent(
                        kind: "MISSED_MANEUVER",
                        stepIndex: nextIdx,
                        alongRoute: distanceAlongRoute,
                        tolerance: nextTol,
                        reason: "GPS_JUMP_PAST_SHORT_SEGMENT"
                    )
                )
                continue
            }
            break
        }
        return events
    }

    static func isNonTurnDeparture(_ instruction: String) -> Bool {
        let lower = instruction.lowercased()
        let isTurn = lower.contains("turn") || lower.contains("rẽ") || lower.contains("quay đầu") ||
            lower.contains("u-turn") || lower.contains("roundabout") || lower.contains("vòng xoay")
        if isTurn { return false }
        return lower.contains("proceed") || lower.contains("head ") || lower.contains("continue") ||
            lower.contains("về hướng") || lower.contains("xuất phát") || lower.contains("tiếp tục") ||
            lower.contains("đi thẳng") || lower.contains("theo ")
    }
}

/// Chronological pending watch alert queue slot:
/// - A future maneuver (higher stepIndex) NEVER overwrites a still-actionable earlier maneuver.
/// - Within the same maneuver (equal stepIndex), a NEAR alert may supersede an EARLY alert.
struct ChronologicalPendingAlert: Equatable {
    let candidate: WatchAlertCandidate?
    let key: String
    let title: String
    let body: String
    var retryCount: Int

    func shouldBeReplaced(by incomingCandidate: WatchAlertCandidate?) -> Bool {
        guard let existing = self.candidate, let incoming = incomingCandidate else {
            // Session-level events (start / reroute / arrival) have candidate == nil and take precedence
            return incomingCandidate == nil
        }
        if incoming.stepIndex < existing.stepIndex {
            return true
        }
        if incoming.stepIndex > existing.stepIndex {
            // Strict chronological invariant: future maneuver must NEVER overwrite current maneuver
            return false
        }
        // Same maneuver: higher priority (lower rawValue, e.g. NEAR < EARLY) supersedes
        return incoming.priority <= existing.priority
    }
}

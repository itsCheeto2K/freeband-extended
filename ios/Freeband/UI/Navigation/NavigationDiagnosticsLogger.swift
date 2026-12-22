import Foundation
import SwiftUI

/// Explicit reasons why a navigation alert was suppressed or deferred.
enum AlertSuppressionReason: String, Codable {
    case duplicateAlert = "DUPLICATE_ALERT"
    case maneuverCompleted = "MANEUVER_COMPLETED"
    case invalidLocation = "INVALID_LOCATION"
    case staleRouteRevision = "STALE_ROUTE_REVISION"
    case cooldown = "COOLDOWN"
    case bluetoothDisconnected = "BLUETOOTH_DISCONNECTED"
    case bleBusy = "BLE_BUSY"
    case previewMode = "PREVIEW_MODE"
    case retryLimitReached = "RETRY_LIMIT_REACHED"
}

struct NavigationDiagnosticEvent: Codable, Identifiable {
    let id: UUID
    let timestamp: Date
    let category: String
    let details: String
}

/// Opt-in ring-buffered diagnostic logger for real-world navigation troubleshooting.
/// Separates critical navigation/notification lifecycle events from high-frequency GPS samples
/// so a 15–30 minute trip never evicts turn, reroute, or BLE dispatch records.
@MainActor
final class NavigationDiagnosticsLogger: ObservableObject {
    @AppStorage("freeband.nav.diagnosticsEnabled") var isEnabled: Bool = false {
        willSet { objectWillChange.send() }
    }

    @Published private(set) var criticalEvents: [NavigationDiagnosticEvent] = []
    @Published private(set) var gpsSamples: [NavigationDiagnosticEvent] = []

    private var lastGPSSampleLogTime: Date?
    private static let maxCriticalEvents = 300
    private static let maxGPSSamples = 200
    private static let routineGPSSampleInterval: TimeInterval = 3.0

    var events: [NavigationDiagnosticEvent] {
        (criticalEvents + gpsSamples).sorted { $0.timestamp < $1.timestamp }
    }

    func record(_ category: String, _ details: String, forceSample: Bool = false) {
        guard isEnabled else { return }
        let now = Date()
        let event = NavigationDiagnosticEvent(id: UUID(), timestamp: now, category: category, details: details)

        if category == "MATCH" {
            if !forceSample, let last = lastGPSSampleLogTime, now.timeIntervalSince(last) < Self.routineGPSSampleInterval {
                return
            }
            lastGPSSampleLogTime = now
            gpsSamples.append(event)
            if gpsSamples.count > Self.maxGPSSamples {
                gpsSamples.removeFirst(gpsSamples.count - Self.maxGPSSamples)
            }
        } else {
            criticalEvents.append(event)
            if criticalEvents.count > Self.maxCriticalEvents {
                criticalEvents.removeFirst(criticalEvents.count - Self.maxCriticalEvents)
            }
        }
    }

    func clear() {
        criticalEvents.removeAll()
        gpsSamples.removeAll()
        lastGPSSampleLogTime = nil
    }

    func exportText() -> String {
        let formatter = ISO8601DateFormatter()
        return events.map { event in
            "[\(formatter.string(from: event.timestamp))] [\(event.category)] \(event.details)"
        }.joined(separator: "\n")
    }
}

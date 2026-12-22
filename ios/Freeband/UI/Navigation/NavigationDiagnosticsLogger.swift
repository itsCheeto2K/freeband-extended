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
}

struct NavigationDiagnosticEvent: Codable, Identifiable {
    let id: UUID
    let timestamp: Date
    let category: String
    let details: String
}

/// Opt-in ring-buffered diagnostic logger for real-world navigation troubleshooting.
/// Off by default; stores logs locally in memory only and supports local export.
@MainActor
final class NavigationDiagnosticsLogger: ObservableObject {
    @AppStorage("freeband.nav.diagnosticsEnabled") var isEnabled: Bool = false {
        willSet { objectWillChange.send() }
    }

    @Published private(set) var events: [NavigationDiagnosticEvent] = []
    private static let maxEvents = 400

    func record(_ category: String, _ details: String) {
        guard isEnabled else { return }
        events.append(
            NavigationDiagnosticEvent(
                id: UUID(),
                timestamp: Date(),
                category: category,
                details: details
            )
        )
        if events.count > Self.maxEvents {
            events.removeFirst(events.count - Self.maxEvents)
        }
    }

    func clear() {
        events.removeAll()
    }

    func exportText() -> String {
        let formatter = ISO8601DateFormatter()
        return events.map { event in
            "[\(formatter.string(from: event.timestamp))] [\(event.category)] \(event.details)"
        }.joined(separator: "\n")
    }
}

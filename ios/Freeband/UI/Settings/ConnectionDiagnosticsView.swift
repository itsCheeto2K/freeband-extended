import CoreBluetooth
import SwiftData
import SwiftUI
import UIKit

/// Settings -> Navigation -> Watch Connection:
/// English diagnostics for BLE transport, authentication, transaction lifecycle, recovery reconnect, and log export.
struct ConnectionDiagnosticsView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var link: BandLink
    @Query(sort: \Band.addedAt) private var bands: [Band]
    @AppStorage("selectedBand") private var selectedBandID = ""

    @State private var copiedLogs = false
    @State private var testStatus: String?

    private var activeBand: Band? {
        bands.first { $0.id.uuidString == selectedBandID } ?? bands.first
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: FBSpace.l) {
                SectionHeader(title: "Connection Status")
                ListCard {
                    ListRow(title: "Bluetooth", value: bluetoothLabel, accessory: .none)
                    ListRow(title: "Stay Connected", value: holdStateLabel, accessory: .none)
                    ListRow(title: "Transport State", value: link.transportState.rawValue, accessory: .none)
                    ListRow(title: "Authentication", value: authenticationLabel, accessory: .none)
                    ListRow(
                        title: "Active Transaction",
                        value: link.activeTransactionID.map { "#\($0) (\(transactionDurationText))" } ?? "None",
                        accessory: .none
                    )
                    ListRow(title: "Last Dispatch", value: link.lastOutcome?.label ?? link.phase.label, accessory: .none)
                    ListRow(title: "Last Error", value: link.lastErrorReason ?? "None", accessory: .none)
                    ListRow(
                        title: "Last Successful Dispatch",
                        value: link.lastDispatchSuccessAt?.formatted(date: .omitted, time: .standard) ?? "Never",
                        accessory: .none,
                        showsDivider: false
                    )
                }

                SectionHeader(title: "Actions")
                Card(padding: FBSpace.m) {
                    VStack(alignment: .leading, spacing: 10) {
                        Button("Send Test Notification") {
                            sendTest()
                        }
                        .buttonStyle(.fbPrimary(fullWidth: true))
                        .disabled(activeBand == nil || link.phase.isBusy || NavigationCoordinator.isAnySessionActive)

                        Button("Reconnect Watch") {
                            link.forceReconnectHold()
                            testStatus = "Restarting Stay Connected session..."
                        }
                        .buttonStyle(.fbSecondary(fullWidth: true))

                        Button(copiedLogs ? "Connection Logs Copied" : "Copy Connection Logs") {
                            let header = [
                                "Bluetooth: \(bluetoothLabel)",
                                "StayConnected: \(holdStateLabel)",
                                "TransportState: \(link.transportState.rawValue)",
                                "Authentication: \(authenticationLabel)",
                                "LastError: \(link.lastErrorReason ?? "none")",
                                "---"
                            ].joined(separator: "\n")
                            UIPasteboard.general.string = header + "\n" + link.log.lines.joined(separator: "\n")
                            copiedLogs = true
                        }
                        .buttonStyle(.fbSecondary(fullWidth: true))

                        if let testStatus {
                            Text(testStatus)
                                .textStyle(.subhead)
                                .foregroundStyle(.textSecondary)
                        }

                        if activeBand == nil {
                            Footnote("No watch selected. Pair or select a watch in Bands first.")
                        } else if NavigationCoordinator.isAnySessionActive {
                            Footnote("Test notifications are disabled during active navigation.")
                        } else {
                            Footnote("Exported connection logs never include authentication keys or secrets.")
                        }
                    }
                }
            }
            .padding(.horizontal, FBSpace.gutter)
            .padding(.bottom, FBSpace.xl)
        }
        .fbScreen()
        .navigationTitle("Watch Connection")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var bluetoothLabel: String {
        switch link.bluetooth {
        case .poweredOn: return "On"
        case .poweredOff: return "Off"
        case .unauthorized: return "Unauthorized"
        case .unsupported: return "Unsupported"
        case .resetting: return "Resetting"
        default: return "Checking"
        }
    }

    private var holdStateLabel: String {
        switch link.holdState {
        case .off: return "Off"
        case .connecting: return "Connecting"
        case .connected: return "Ready"
        }
    }

    private var authenticationLabel: String {
        switch link.transportState {
        case .ready, .transactionActive: return "Authenticated"
        case .authenticating: return "Authenticating"
        case .failed: return "Failed"
        default: return "Not Authenticated"
        }
    }

    private var transactionDurationText: String {
        guard let started = link.transactionStartedAt else { return "0.0s" }
        return String(format: "%.1fs", max(0, Date().timeIntervalSince(started)))
    }

    private func sendTest() {
        guard let band = activeBand else {
            testStatus = "No watch selected."
            return
        }
        guard !NavigationCoordinator.isAnySessionActive else {
            testStatus = "Disabled during active navigation."
            return
        }
        model.notify(band, title: "Freeband", body: "Watch connection test")
        testStatus = "Dispatched via \(link.transportState.rawValue)."
    }
}

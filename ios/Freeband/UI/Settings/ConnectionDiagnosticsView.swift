import CoreBluetooth
import SwiftData
import SwiftUI
import UIKit

/// Cài đặt → Kết nối đồng hồ:
/// Live BLE transport, authentication, transaction lifecycle, recovery reconnect, and log export.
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
                SectionHeader(title: "Trạng thái BLE")
                ListCard {
                    ListRow(title: "Bluetooth", value: bluetoothLabel, accessory: .none)
                    ListRow(title: "Stay Connected", value: holdStateLabel, accessory: .none)
                    ListRow(title: "Transport", value: link.transportState.rawValue, accessory: .none)
                    ListRow(
                        title: "Giao dịch BLE",
                        value: link.activeTransactionID.map { "#\($0) (\(transactionDurationText))" } ?? "Không có",
                        accessory: .none
                    )
                    ListRow(title: "Kết quả gần nhất", value: link.lastOutcome?.label ?? link.phase.label, accessory: .none)
                    ListRow(title: "Lỗi gần nhất", value: link.lastErrorReason ?? "Không có", accessory: .none)
                    ListRow(
                        title: "Gửi thành công lúc",
                        value: link.lastDispatchSuccessAt?.formatted(date: .omitted, time: .standard) ?? "Chưa có",
                        accessory: .none,
                        showsDivider: false
                    )
                }

                SectionHeader(title: "Thao tác")
                Card(padding: FBSpace.m) {
                    VStack(alignment: .leading, spacing: 10) {
                        Button("Gửi thông báo thử") {
                            sendTest()
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(activeBand == nil || link.phase.isBusy || NavigationCoordinator.isAnySessionActive)

                        Button("Kết nối lại") {
                            link.forceReconnectHold()
                            testStatus = "Đang khởi động lại kết nối Stay Connected..."
                        }
                        .buttonStyle(.bordered)

                        Button(copiedLogs ? "Đã sao chép nhật ký kết nối" : "Sao chép nhật ký kết nối") {
                            let header = [
                                "Bluetooth: \(bluetoothLabel)",
                                "StayConnected: \(holdStateLabel)",
                                "Transport: \(link.transportState.rawValue)",
                                "LastError: \(link.lastErrorReason ?? "none")",
                                "---"
                            ].joined(separator: "\n")
                            UIPasteboard.general.string = header + "\n" + link.log.lines.joined(separator: "\n")
                            copiedLogs = true
                        }
                        .buttonStyle(.bordered)

                        if let testStatus {
                            Text(testStatus)
                                .textStyle(.subhead)
                                .foregroundStyle(.textSecondary)
                        }

                        Footnote("Nhật ký không chứa khóa xác thực hay thông tin bảo mật.")
                    }
                }
            }
            .padding(.horizontal, FBSpace.gutter)
            .padding(.bottom, FBSpace.xl)
        }
        .fbScreen()
        .navigationTitle("Kết nối đồng hồ")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var bluetoothLabel: String {
        switch link.bluetooth {
        case .poweredOn: return "Bật"
        case .poweredOff: return "Tắt"
        case .unauthorized: return "Chưa cấp quyền"
        case .unsupported: return "Không hỗ trợ"
        case .resetting: return "Đang đặt lại"
        default: return "Đang kiểm tra"
        }
    }

    private var holdStateLabel: String {
        switch link.holdState {
        case .off: return "Tắt"
        case .connecting: return "Đang kết nối"
        case .connected: return "Sẵn sàng"
        }
    }

    private var transactionDurationText: String {
        guard let started = link.transactionStartedAt else { return "0.0s" }
        return String(format: "%.1fs", max(0, Date().timeIntervalSince(started)))
    }

    private func sendTest() {
        guard let band = activeBand else {
            testStatus = "Chưa chọn đồng hồ."
            return
        }
        guard !NavigationCoordinator.isAnySessionActive else {
            testStatus = "Đang dẫn đường — tạm khóa gửi thử."
            return
        }
        model.notify(band, title: "Freeband", body: "Kiểm tra kết nối Redmi Watch")
        testStatus = "Đã gửi yêu cầu qua kênh \(link.transportState.rawValue)."
    }
}

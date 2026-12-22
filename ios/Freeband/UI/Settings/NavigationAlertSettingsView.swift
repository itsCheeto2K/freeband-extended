import SwiftData
import SwiftUI
import UIKit

enum ArrowCompatibilityVerdict: String, Codable, CaseIterable, Identifiable {
    case notTested = "NOT TESTED"
    case pass = "PASS"
    case fail = "FAIL"
    case partial = "PARTIAL"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .notTested: return "Chưa kiểm tra"
        case .pass: return "PASS"
        case .fail: return "FAIL"
        case .partial: return "PARTIAL"
        }
    }
}

struct ArrowCompatibilityRecord: Codable, Equatable {
    var verdict: ArrowCompatibilityVerdict
    var note: String
}

private struct ArrowTestItem: Identifiable, Equatable {
    let id: String
    let styleLabel: String
    let maneuverLabel: String
    let symbol: String
    let codePoints: String
    let message: WatchAlertMessage
}

/// Settings -> Thông báo điều hướng:
/// - Selectable arrow style (`Emoji`, `Unicode`, `Decorative`, `Text Only`)
/// - Live 3-line preview
/// - Single test send via production `AppModel.notify` (disabled during active navigation)
/// - Sequential Arrow Compatibility Test Mode (Individual, Full Style, Right-Arrow Comparison)
/// - Local compatibility recording & Markdown clipboard export
struct NavigationAlertSettingsView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var link: BandLink
    @Query(sort: \Band.addedAt) private var bands: [Band]
    @AppStorage("selectedBand") private var selectedBandID = ""
    @AppStorage(NavigationArrowStyle.storageKey) private var storedArrowStyle = NavigationArrowStyle.unicode.rawValue

    @State private var selectedManeuver: NavigationManeuverKind = .right
    @State private var activeSequence: [ArrowTestItem] = []
    @State private var sequenceIndex: Int = 0
    @State private var sequenceTitle: String = ""
    @State private var dispatchNote: String?
    @State private var copiedNotice = false
    @State private var results: [String: ArrowCompatibilityRecord] = Self.loadResults()
    @State private var overrides: [String: ManeuverGlyphConfiguration] = NavigationArrowRegistry.loadOverrides()

    private static let resultsKey = "freeband.watch.arrowCompatResults"

    private var selectedStyle: NavigationArrowStyle {
        get { NavigationArrowStyle(rawValue: storedArrowStyle) ?? .unicode }
    }

    private var activeBand: Band? {
        bands.first { $0.id.uuidString == selectedBandID } ?? bands.first
    }

    private var currentPreview: WatchAlertMessage {
        WatchNotificationFormatter.formatPreviewOrTest(
            distanceMeters: 50,
            maneuver: selectedManeuver,
            style: selectedStyle,
            overrides: overrides
        )
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: FBSpace.l) {
                arrowStyleSection
                perManeuverOverrideSection
                previewSection
                individualTestSection
                batchTestSection
                if !activeSequence.isEmpty {
                    activeSequenceCard
                }
                exportSection
            }
            .padding(.horizontal, FBSpace.gutter)
            .padding(.bottom, FBSpace.xl)
        }
        .fbScreen()
        .navigationTitle("Thông báo điều hướng")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var perManeuverOverrideSection: some View {
        VStack(alignment: .leading, spacing: FBSpace.xs) {
            SectionHeader(title: "Tùy chỉnh từng hướng (Hybrid)")
            ListCard {
                ForEach(Array(NavigationManeuverKind.allCases.enumerated()), id: \.element.id) { idx, kind in
                    let effective = NavigationArrowRegistry.resolvedSymbol(for: kind, globalStyle: selectedStyle, overrides: overrides)
                    let candidates = NavigationArrowRegistry.candidateGlyphs(for: kind)
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(kind.vietnameseInstruction)
                                .textStyle(.body)
                                .foregroundStyle(.textPrimary)
                            Spacer()
                            Menu {
                                Button("Tự động (\(NavigationArrowRegistry.symbol(for: kind, style: selectedStyle)))") {
                                    overrides.removeValue(forKey: kind.rawValue)
                                    NavigationArrowRegistry.saveOverrides(overrides)
                                }
                                Button("Unicode (\(NavigationArrowRegistry.symbol(for: kind, style: .unicode)))") {
                                    overrides[kind.rawValue] = ManeuverGlyphConfiguration(mode: .unicode, customSymbol: nil)
                                    NavigationArrowRegistry.saveOverrides(overrides)
                                }
                                Button("Emoji (\(NavigationArrowRegistry.symbol(for: kind, style: .emoji)))") {
                                    overrides[kind.rawValue] = ManeuverGlyphConfiguration(mode: .emoji, customSymbol: nil)
                                    NavigationArrowRegistry.saveOverrides(overrides)
                                }
                                Button("Text Only (Không mũi tên)") {
                                    overrides[kind.rawValue] = ManeuverGlyphConfiguration(mode: .textOnly, customSymbol: nil)
                                    NavigationArrowRegistry.saveOverrides(overrides)
                                }
                                ForEach(candidates, id: \.self) { cand in
                                    Button("Chọn \(cand) (\(NavigationArrowRegistry.codePoints(of: cand)))") {
                                        overrides[kind.rawValue] = ManeuverGlyphConfiguration(mode: .customSymbol, customSymbol: cand)
                                        NavigationArrowRegistry.saveOverrides(overrides)
                                    }
                                }
                            } label: {
                                Text(effective.isEmpty ? "Text Only" : effective)
                                    .font(.system(size: 14, weight: .semibold))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 4)
                                    .background(Capsule().fill(Color.black.opacity(0.18)))
                            }
                        }
                        .padding(.horizontal, FBSpace.m)
                        .padding(.vertical, 8)
                        if idx < NavigationManeuverKind.allCases.count - 1 {
                            Rectangle().fill(.hairline).frame(height: FBStroke.hairline).padding(.leading, FBSpace.m)
                        }
                    }
                }
            }
            Footnote("Ghi đè riêng cho từng hướng chưa hỗ trợ Unicode trên đồng hồ (ví dụ Quay đầu, Vòng xoay, Bắt đầu).")
        }
    }

    // MARK: - 5.1 Kiểu mũi tên

    private var arrowStyleSection: some View {
        VStack(alignment: .leading, spacing: FBSpace.xs) {
            SectionHeader(title: "Kiểu mũi tên")
            ListCard {
                ForEach(Array(NavigationArrowStyle.allCases.enumerated()), id: \.element.id) { idx, style in
                    let isSelected = selectedStyle == style
                    Button {
                        storedArrowStyle = style.rawValue
                    } label: {
                        ListRow(
                            title: "\(style.title) — \(style.representativeSymbol)",
                            systemImage: isSelected ? "checkmark.circle.fill" : "circle",
                            accessory: .none,
                            showsDivider: idx < NavigationArrowStyle.allCases.count - 1
                        )
                    }
                    .buttonStyle(.fbRow)
                }
            }
            Footnote("Chỉ thay đổi cách hiển thị mũi tên trên đồng hồ; không ảnh hưởng đến GPS hay thuật toán dẫn đường.")
        }
    }

    // MARK: - 5.2 Xem trước thông báo

    private var previewSection: some View {
        VStack(alignment: .leading, spacing: FBSpace.xs) {
            SectionHeader(title: "Xem trước thông báo")
            Card(padding: FBSpace.m) {
                VStack(alignment: .leading, spacing: 10) {
                    Picker("Hướng rẽ", selection: $selectedManeuver) {
                        ForEach(NavigationManeuverKind.allCases) { kind in
                            Text(kind.vietnameseInstruction).tag(kind)
                        }
                    }
                    .pickerStyle(.menu)

                    VStack(alignment: .leading, spacing: 4) {
                        Text(currentPreview.title)
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(.textPrimary)
                        Text(currentPreview.body)
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(.textPrimary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Color.black.opacity(0.18))
                    )

                    Footnote("Xem trước trên iPhone. Hiển thị thực tế trên Xiaomi Redmi Watch 5 Active phụ thuộc firmware đồng hồ.")
                }
            }
        }
    }

    // MARK: - 5.3 & Mode A — Individual Test

    private var individualTestSection: some View {
        VStack(alignment: .leading, spacing: FBSpace.xs) {
            SectionHeader(title: "Gửi thông báo thử (Mode A)")
            Card(padding: FBSpace.m) {
                VStack(alignment: .leading, spacing: 10) {
                    let symbol = NavigationArrowRegistry.symbol(for: selectedManeuver, style: selectedStyle)
                    let codePoints = symbol.isEmpty ? "Không có" : NavigationArrowRegistry.codePoints(of: symbol)
                    Text("Ký tự: \(symbol.isEmpty ? "(Text Only)" : symbol)  (\(codePoints))")
                        .textStyle(.subhead)
                        .foregroundStyle(.textSecondary)

                    Button {
                        sendTestMessage(currentPreview)
                    } label: {
                        Text("Gửi thông báo thử đến đồng hồ")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!canDispatchTest)

                    if let dispatchNote {
                        Text(dispatchNote)
                            .textStyle(.subhead)
                            .foregroundStyle(.textSecondary)
                    }
                    if activeBand == nil {
                        Footnote("Chưa chọn hoặc chưa kết nối Redmi Watch 5 Active.")
                    } else if NavigationCoordinator.isAnySessionActive {
                        Footnote("Đã tạm khóa gửi thử khi đang trong phiên dẫn đường thực tế.")
                    }
                }
            }
        }
    }

    // MARK: - 6. Mode B — Full Style Test & Right Arrow Comparison

    private var batchTestSection: some View {
        VStack(alignment: .leading, spacing: FBSpace.xs) {
            SectionHeader(title: "Kiểm tra tương thích ký tự (Mode B)")
            ListCard {
                batchRow("Kiểm thử Emoji Arrow", icon: "face.smiling") {
                    startBatch(title: "Emoji Arrow", items: makeBatchItems(for: .emoji))
                }
                batchRow("Kiểm thử Unicode Arrow", icon: "arrow.right") {
                    startBatch(title: "Unicode Arrow", items: makeBatchItems(for: .unicode))
                }
                batchRow("Kiểm thử Decorative Arrow", icon: "sparkles") {
                    startBatch(title: "Decorative Arrow", items: makeBatchItems(for: .decorative))
                }
                batchRow("So sánh mũi tên phải (➡️ / ➡ / → / ➜)", icon: "arrow.left.and.right") {
                    startBatch(title: "So sánh mũi tên phải", items: makeRightArrowComparisonItems())
                }
                batchRow("Kiểm thử ký tự thay thế (Hybrid Matrix)", icon: "checklist", last: true) {
                    startBatch(title: "Hybrid Candidate Matrix", items: makeHybridCandidateItems())
                }
            }
        }
    }

    private func batchRow(_ title: String, icon: String, last: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            ListRow(title: title, systemImage: icon, accessory: .none, showsDivider: !last)
        }
        .buttonStyle(.fbRow)
    }

    // MARK: - Sequential Runner + Result Recording (§7)

    private var activeSequenceCard: some View {
        let item = activeSequence[sequenceIndex]
        let currentRecord = results[item.id] ?? ArrowCompatibilityRecord(verdict: .notTested, note: "")

        return VStack(alignment: .leading, spacing: FBSpace.xs) {
            SectionHeader(title: "\(sequenceTitle) — \(sequenceIndex + 1)/\(activeSequence.count)")
            Card(padding: FBSpace.m) {
                VStack(alignment: .leading, spacing: 12) {
                    Text("\(item.maneuverLabel): \(item.symbol)  (\(item.codePoints))")
                        .textStyle(.headline)
                        .foregroundStyle(.textPrimary)

                    HStack(spacing: 8) {
                        Button("Gửi thử") {
                            sendTestMessage(item.message)
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(!canDispatchTest)

                        Button("Gửi lại") {
                            sendTestMessage(item.message)
                        }
                        .buttonStyle(.bordered)
                        .disabled(!canDispatchTest)

                        Button("Tiếp theo") {
                            if sequenceIndex + 1 < activeSequence.count {
                                sequenceIndex += 1
                            }
                        }
                        .buttonStyle(.bordered)
                        .disabled(sequenceIndex + 1 >= activeSequence.count)

                        Button("Dừng") {
                            activeSequence = []
                            sequenceIndex = 0
                        }
                        .buttonStyle(.bordered)
                    }

                    // Manual observation verdict recording (never auto-marked PASS by BLE)
                    Picker(
                        "Kết quả trên đồng hồ",
                        selection: Binding(
                            get: { currentRecord.verdict },
                            set: { newVerdict in
                                var updated = currentRecord
                                updated.verdict = newVerdict
                                results[item.id] = updated
                                Self.saveResults(results)
                            }
                        )
                    ) {
                        ForEach(ArrowCompatibilityVerdict.allCases) { verdict in
                            Text(verdict.label).tag(verdict)
                        }
                    }
                    .pickerStyle(.segmented)

                    TextField(
                        "Ghi chú quan sát (tùy chọn)",
                        text: Binding(
                            get: { currentRecord.note },
                            set: { newNote in
                                var updated = currentRecord
                                updated.note = newNote
                                results[item.id] = updated
                                Self.saveResults(results)
                            }
                        )
                    )
                    .textFieldStyle(.roundedBorder)
                }
            }
        }
    }

    // MARK: - 7. Export Results

    private var exportSection: some View {
        VStack(alignment: .leading, spacing: FBSpace.xs) {
            SectionHeader(title: "Báo cáo tương thích")
            Card(padding: FBSpace.m) {
                VStack(alignment: .leading, spacing: 10) {
                    Button {
                        UIPasteboard.general.string = buildMarkdownReport()
                        copiedNotice = true
                    } label: {
                        Text(copiedNotice ? "Đã sao chép kết quả kiểm thử" : "Sao chép kết quả kiểm thử")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)

                    Footnote("Xuất báo cáo Markdown offline (model, firmware, phiên bản app, ký tự, Unicode code points, kết quả PASS/FAIL/PARTIAL).")
                }
            }
        }
    }

    // MARK: - Helpers

    private var canDispatchTest: Bool {
        activeBand != nil && !link.phase.isBusy && !NavigationCoordinator.isAnySessionActive
    }

    private func sendTestMessage(_ message: WatchAlertMessage) {
        guard let band = activeBand else {
            dispatchNote = "Chưa kết nối đồng hồ."
            return
        }
        guard !NavigationCoordinator.isAnySessionActive else {
            dispatchNote = "Đang dẫn đường thực tế — không gửi thông báo thử."
            return
        }
        guard !link.phase.isBusy else {
            dispatchNote = "Đồng hồ đang bận, vui lòng chờ vài giây."
            return
        }
        model.notify(band, title: message.title, body: message.body)
        dispatchNote = "Đã bắt đầu gửi qua BLE (\(band.shortName)). Hãy quan sát trực tiếp trên màn hình đồng hồ."
    }

    private func startBatch(title: String, items: [ArrowTestItem]) {
        sequenceTitle = title
        activeSequence = items
        sequenceIndex = 0
        dispatchNote = nil
    }

    private func makeBatchItems(for style: NavigationArrowStyle) -> [ArrowTestItem] {
        NavigationManeuverKind.allCases.map { maneuver in
            let symbol = NavigationArrowRegistry.symbol(for: maneuver, style: style)
            return ArrowTestItem(
                id: "\(style.rawValue)-\(maneuver.rawValue)",
                styleLabel: style.title,
                maneuverLabel: maneuver.vietnameseInstruction,
                symbol: symbol,
                codePoints: NavigationArrowRegistry.codePoints(of: symbol),
                message: WatchNotificationFormatter.formatPreviewOrTest(maneuver: maneuver, style: style)
            )
        }
    }

    private func makeRightArrowComparisonItems() -> [ArrowTestItem] {
        let candidates: [(id: String, label: String, symbol: String)] = [
            ("cmp-emoji-fe0f", "Emoji VS16", "\u{27A1}\u{FE0F}"),
            ("cmp-text-27a1", "Text 27A1", "\u{27A1}"),
            ("cmp-unicode-2192", "Unicode 2192", "\u{2192}"),
            ("cmp-decorative-279c", "Decorative 279C", "\u{279C}")
        ]
        return candidates.map { c in
            ArrowTestItem(
                id: c.id,
                styleLabel: c.label,
                maneuverLabel: "Rẽ phải",
                symbol: c.symbol,
                codePoints: NavigationArrowRegistry.codePoints(of: c.symbol),
                message: WatchNotificationFormatter.formatPreviewOrTest(
                    maneuver: .right,
                    style: .unicode,
                    symbolOverride: c.symbol
                )
            )
        }
    }

    private func makeHybridCandidateItems() -> [ArrowTestItem] {
        let targets: [NavigationManeuverKind] = [.uTurnLeft, .uTurnRight, .roundabout, .roundaboutExit, .navigationStarted]
        var items: [ArrowTestItem] = []
        for kind in targets {
            for cand in NavigationArrowRegistry.candidateGlyphs(for: kind) {
                let cp = NavigationArrowRegistry.codePoints(of: cand)
                items.append(
                    ArrowTestItem(
                        id: "hybrid-\(kind.rawValue)-\(cp)",
                        styleLabel: "Hybrid",
                        maneuverLabel: kind.vietnameseInstruction,
                        symbol: cand,
                        codePoints: cp,
                        message: WatchNotificationFormatter.formatPreviewOrTest(
                            distanceMeters: kind == .uTurnLeft || kind == .uTurnRight ? 80 : 150,
                            maneuver: kind,
                            style: .unicode,
                            symbolOverride: cand
                        )
                    )
                )
            }
        }
        return items
    }

    private func buildMarkdownReport() -> String {
        let appVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "unknown"
        let deviceName = activeBand?.shortName ?? "Redmi Watch 5 Active (Chưa chọn)"
        let firmware = activeBand?.firmware ?? "Không rõ"

        var lines: [String] = [
            "# Redmi Watch 5 Active — Arrow Compatibility Report",
            "- Device: \(deviceName)",
            "- Firmware: \(firmware)",
            "- App Version: \(appVersion)",
            "",
            "| Style | Maneuver | Char | Code Points | Result | Notes |",
            "|---|---|---|---|---|---|"
        ]

        let allItems = makeBatchItems(for: .emoji)
            + makeBatchItems(for: .unicode)
            + makeBatchItems(for: .decorative)
            + makeRightArrowComparisonItems()
            + makeHybridCandidateItems()

        for item in allItems {
            let rec = results[item.id] ?? ArrowCompatibilityRecord(verdict: .notTested, note: "")
            let safeNote = rec.note.replacingOccurrences(of: "|", with: "/")
            lines.append("| \(item.styleLabel) | \(item.maneuverLabel) | \(item.symbol) | `\(item.codePoints)` | \(rec.verdict.rawValue) | \(safeNote) |")
        }
        return lines.joined(separator: "\n")
    }

    private static func loadResults() -> [String: ArrowCompatibilityRecord] {
        guard let data = UserDefaults.standard.data(forKey: resultsKey),
              let decoded = try? JSONDecoder().decode([String: ArrowCompatibilityRecord].self, from: data) else {
            return [:]
        }
        return decoded
    }

    private static func saveResults(_ results: [String: ArrowCompatibilityRecord]) {
        if let data = try? JSONEncoder().encode(results) {
            UserDefaults.standard.set(data, forKey: resultsKey)
        }
    }
}

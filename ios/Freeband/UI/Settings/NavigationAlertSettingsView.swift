import SwiftUI

/// Settings -> Navigation -> Navigation Alerts:
/// English UI for per-maneuver symbol customization and alert timing preferences,
/// while preserving Vietnamese turn-by-turn smartwatch notification payloads.
struct NavigationAlertSettingsView: View {
    @AppStorage(NavigationArrowStyle.storageKey) private var storedArrowStyle = NavigationArrowStyle.unicode.rawValue
    @AppStorage("freeband.watch.alertVerbosity") private var storedVerbosity = WatchAlertVerbosity.standard.rawValue
    @AppStorage("freeband.watch.latencySeconds") private var estimatedLatencySeconds: Double = 3.0

    @State private var selectedManeuver: NavigationManeuverKind = .right
    @State private var overrides: [String: ManeuverGlyphConfiguration] = NavigationArrowRegistry.migrateLegacyGlobalStyleIfNeeded()

    private var globalFallbackStyle: NavigationArrowStyle {
        NavigationArrowStyle(rawValue: storedArrowStyle) ?? .unicode
    }

    private var selectedVerbosity: WatchAlertVerbosity {
        WatchAlertVerbosity(rawValue: storedVerbosity) ?? .standard
    }

    private var currentPreview: WatchAlertMessage {
        WatchNotificationFormatter.formatPreviewOrTest(
            distanceMeters: 50,
            maneuver: selectedManeuver,
            style: globalFallbackStyle,
            overrides: overrides
        )
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: FBSpace.l) {
                perManeuverSection
                timingSection
                previewSection
            }
            .padding(.horizontal, FBSpace.gutter)
            .padding(.bottom, FBSpace.xl)
        }
        .fbScreen()
        .navigationTitle("Navigation Alerts")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            overrides = NavigationArrowRegistry.migrateLegacyGlobalStyleIfNeeded()
        }
    }

    // MARK: - Per-Maneuver Symbol Customization

    private var perManeuverSection: some View {
        VStack(alignment: .leading, spacing: FBSpace.xs) {
            SectionHeader(title: "Maneuver Symbols")
            ListCard {
                ForEach(Array(NavigationManeuverKind.allCases.enumerated()), id: \.element.id) { idx, kind in
                    let effective = NavigationArrowRegistry.resolvedSymbol(
                        for: kind,
                        globalStyle: globalFallbackStyle,
                        overrides: overrides
                    )
                    let candidates = NavigationArrowRegistry.candidateGlyphs(for: kind)
                    VStack(alignment: .leading, spacing: 0) {
                        HStack {
                            Text(kind.englishTitle)
                                .textStyle(.body)
                                .foregroundStyle(.textPrimary)
                            Spacer()
                            Menu {
                                Button("Unicode (\(NavigationArrowRegistry.symbol(for: kind, style: .unicode)))") {
                                    overrides[kind.rawValue] = ManeuverGlyphConfiguration(mode: .unicode, customSymbol: nil)
                                    NavigationArrowRegistry.saveOverrides(overrides)
                                }
                                Button("Emoji (\(NavigationArrowRegistry.symbol(for: kind, style: .emoji)))") {
                                    overrides[kind.rawValue] = ManeuverGlyphConfiguration(mode: .emoji, customSymbol: nil)
                                    NavigationArrowRegistry.saveOverrides(overrides)
                                }
                                Button("Text Only") {
                                    overrides[kind.rawValue] = ManeuverGlyphConfiguration(mode: .textOnly, customSymbol: nil)
                                    NavigationArrowRegistry.saveOverrides(overrides)
                                }
                                ForEach(candidates, id: \.self) { cand in
                                    Button("Use \(cand) (\(NavigationArrowRegistry.codePoints(of: cand)))") {
                                        overrides[kind.rawValue] = ManeuverGlyphConfiguration(mode: .customSymbol, customSymbol: cand)
                                        NavigationArrowRegistry.saveOverrides(overrides)
                                    }
                                }
                            } label: {
                                Text(effective.isEmpty ? "Text Only" : effective)
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(.textPrimary)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 4)
                                    .background(Capsule().fill(Color.black.opacity(0.18)))
                            }
                            .accessibilityLabel(Text("Select symbol for \(kind.englishTitle)"))
                        }
                        .padding(.horizontal, FBSpace.m)
                        .padding(.vertical, 10)

                        if idx < NavigationManeuverKind.allCases.count - 1 {
                            Rectangle().fill(.hairline).frame(height: FBStroke.hairline).padding(.leading, FBSpace.m)
                        }
                    }
                }
            }
            Footnote("Customize the symbol shown on your smartwatch for each maneuver. Changes apply without altering navigation logic.")
        }
    }

    // MARK: - Alert Timing

    private var timingSection: some View {
        VStack(alignment: .leading, spacing: FBSpace.xs) {
            SectionHeader(title: "Alert Timing")
            Card(padding: FBSpace.m) {
                VStack(alignment: .leading, spacing: 12) {
                    Picker("Alert Frequency", selection: $storedVerbosity) {
                        ForEach(WatchAlertVerbosity.allCases) { mode in
                            Text(mode.title).tag(mode.rawValue)
                        }
                    }
                    .pickerStyle(.segmented)

                    Text(verbosityDescription(selectedVerbosity))
                        .textStyle(.subhead)
                        .foregroundStyle(.textSecondary)

                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("Delivery Lead Compensation")
                                .textStyle(.subhead)
                                .foregroundStyle(.textPrimary)
                            Spacer()
                            Text(String(format: "%.1f s", estimatedLatencySeconds))
                                .textStyle(.subhead)
                                .foregroundStyle(.textSecondary)
                        }
                        Slider(value: $estimatedLatencySeconds, in: 0...6, step: 0.5)
                    }
                }
            }
            Footnote("Triggers earlier at higher speeds (up to 150 m lead) to compensate for GPS and BLE notification latency.")
        }
    }

    // MARK: - Live Payload Preview

    private var previewSection: some View {
        VStack(alignment: .leading, spacing: FBSpace.xs) {
            SectionHeader(title: "Notification Preview")
            Card(padding: FBSpace.m) {
                VStack(alignment: .leading, spacing: 10) {
                    Picker("Maneuver", selection: $selectedManeuver) {
                        ForEach(NavigationManeuverKind.allCases) { kind in
                            Text(kind.englishTitle).tag(kind)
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

                    Footnote("Watch notifications retain Vietnamese street and turn text.")
                }
            }
        }
    }

    private func verbosityDescription(_ mode: WatchAlertVerbosity) -> String {
        switch mode {
        case .minimal: return "1 alert per maneuver (50 m)"
        case .standard: return "2 alerts per maneuver (200 m, 50 m)"
        case .detailed: return "Up to 4 alerts per maneuver (200 m, 100 m, 50 m, 20 m)"
        }
    }
}

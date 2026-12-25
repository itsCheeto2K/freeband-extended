import Foundation

/// Selectable arrow presentation style for Xiaomi Redmi Watch 5 Active turn notifications.
/// Default is `.unicode` per Sprint 3.0.3.1.
enum NavigationArrowStyle: String, Codable, CaseIterable, Identifiable {
    case emoji
    case unicode
    case decorative
    case textOnly

    var id: String { rawValue }
    static let storageKey = "freeband.watch.arrowStyle"

    var title: String {
        switch self {
        case .emoji: return "Emoji Arrow"
        case .unicode: return "Unicode Arrow"
        case .decorative: return "Decorative Arrow"
        case .textOnly: return "Text Only"
        }
    }

    var representativeSymbol: String {
        switch self {
        case .emoji: return "➡️"
        case .unicode: return "→"
        case .decorative: return "➜"
        case .textOnly: return "Không sử dụng mũi tên"
        }
    }
}

/// Canonical maneuver and session-event categories mapped to candidate symbols per style.
enum NavigationManeuverKind: String, Codable, CaseIterable, Identifiable {
    case straight
    case left
    case right
    case slightLeft
    case slightRight
    case uTurnLeft
    case uTurnRight
    case roundabout
    case roundaboutExit
    case navigationStarted
    case arrival

    var id: String { rawValue }

    var vietnameseInstruction: String {
        switch self {
        case .straight: return "Đi thẳng"
        case .left: return "Rẽ trái"
        case .right: return "Rẽ phải"
        case .slightLeft: return "Chếch trái"
        case .slightRight: return "Chếch phải"
        case .uTurnLeft: return "Quay đầu trái"
        case .uTurnRight: return "Quay đầu phải"
        case .roundabout: return "Vào vòng xoay"
        case .roundaboutExit: return "Ra lối ra số 2"
        case .navigationStarted: return "Bắt đầu điều hướng"
        case .arrival: return "Đến nơi"
        }
    }

    var englishTitle: String {
        switch self {
        case .straight: return "Straight"
        case .left: return "Turn Left"
        case .right: return "Turn Right"
        case .slightLeft: return "Slight Left"
        case .slightRight: return "Slight Right"
        case .uTurnLeft: return "U-turn Left"
        case .uTurnRight: return "U-turn Right"
        case .roundabout: return "Roundabout Entry"
        case .roundaboutExit: return "Roundabout Exit"
        case .navigationStarted: return "Navigation Started"
        case .arrival: return "Arrival"
        }
    }

    var sampleStreet: String {
        switch self {
        case .roundabout: return "Vòng xoay"
        case .roundaboutExit: return "Đường tiếp theo"
        case .navigationStarted: return "Huỳnh Văn Bánh"
        case .arrival: return "Điểm đến"
        default: return "Huỳnh Văn Bánh"
        }
    }
}

/// Per-maneuver override mode allowing Unicode, Emoji, Text Only, or a tested candidate glyph.
enum ManeuverGlyphOverrideMode: String, Codable, CaseIterable, Identifiable {
    case auto
    case unicode
    case emoji
    case textOnly
    case customSymbol

    var id: String { rawValue }

    var title: String {
        switch self {
        case .auto: return "Tự động (theo kiểu chung)"
        case .unicode: return "Unicode"
        case .emoji: return "Emoji"
        case .textOnly: return "Text Only"
        case .customSymbol: return "Ký tự đã chọn"
        }
    }
}

struct ManeuverGlyphConfiguration: Codable, Equatable {
    var mode: ManeuverGlyphOverrideMode
    var customSymbol: String?
}

/// Centralized arrow glyph registry + hybrid per-maneuver overrides + UTF-8 helpers.
enum NavigationArrowRegistry {
    static let overridesStorageKey = "freeband.watch.maneuverOverrides"
    static let migrationCompletedKey = "freeband.watch.maneuverMigrationV1"

    /// Idempotently migrates any legacy global style + partial overrides into explicit per-maneuver
    /// configurations so removing the global style UI never alters existing smartwatch notifications.
    @discardableResult
    static func migrateLegacyGlobalStyleIfNeeded() -> [String: ManeuverGlyphConfiguration] {
        var overrides = loadOverrides()
        guard !UserDefaults.standard.bool(forKey: migrationCompletedKey) else {
            return overrides
        }
        let legacyRaw = UserDefaults.standard.string(forKey: NavigationArrowStyle.storageKey)
        let legacyStyle = legacyRaw.flatMap(NavigationArrowStyle.init(rawValue:)) ?? .unicode

        for kind in NavigationManeuverKind.allCases {
            if let existing = overrides[kind.rawValue], existing.mode != .auto {
                continue
            }
            let effectiveMode: ManeuverGlyphOverrideMode
            switch legacyStyle {
            case .unicode: effectiveMode = .unicode
            case .emoji: effectiveMode = .emoji
            case .textOnly: effectiveMode = .textOnly
            case .decorative:
                let sym = symbol(for: kind, style: .decorative)
                overrides[kind.rawValue] = ManeuverGlyphConfiguration(mode: .customSymbol, customSymbol: sym)
                continue
            }
            overrides[kind.rawValue] = ManeuverGlyphConfiguration(mode: effectiveMode, customSymbol: nil)
        }
        saveOverrides(overrides)
        UserDefaults.standard.set(true, forKey: migrationCompletedKey)
        return overrides
    }

    static func loadOverrides() -> [String: ManeuverGlyphConfiguration] {
        guard let data = UserDefaults.standard.data(forKey: overridesStorageKey),
              let decoded = try? JSONDecoder().decode([String: ManeuverGlyphConfiguration].self, from: data) else {
            return [:]
        }
        return decoded
    }

    static func saveOverrides(_ overrides: [String: ManeuverGlyphConfiguration]) {
        if let data = try? JSONEncoder().encode(overrides) {
            UserDefaults.standard.set(data, forKey: overridesStorageKey)
        }
    }

    /// Resolves the effective glyph for a maneuver, giving per-maneuver overrides precedence over `globalStyle`.
    static func resolvedSymbol(
        for maneuver: NavigationManeuverKind,
        globalStyle: NavigationArrowStyle,
        overrides: [String: ManeuverGlyphConfiguration] = loadOverrides()
    ) -> String {
        guard let config = overrides[maneuver.rawValue] else {
            return symbol(for: maneuver, style: globalStyle)
        }
        switch config.mode {
        case .auto:
            return symbol(for: maneuver, style: globalStyle)
        case .unicode:
            return symbol(for: maneuver, style: .unicode)
        case .emoji:
            return symbol(for: maneuver, style: .emoji)
        case .textOnly:
            return ""
        case .customSymbol:
            if let custom = config.customSymbol, !custom.isEmpty {
                return custom
            }
            return symbol(for: maneuver, style: globalStyle)
        }
    }

    /// Candidate glyphs for physical smartwatch compatibility testing (unverified until user marks PASS).
    static func candidateGlyphs(for maneuver: NavigationManeuverKind) -> [String] {
        switch maneuver {
        case .uTurnLeft:
            return ["↶", "🔙", "↩️", "⬅️"]
        case .uTurnRight:
            return ["↷", "🔙", "↪️", "➡️"]
        case .roundabout:
            return ["⟳", "🔄", "🔃"]
        case .roundaboutExit:
            return ["↗", "🔄"]
        case .navigationStarted:
            return ["▶️", "▶", "🚦", "🧭"]
        default:
            return [symbol(for: maneuver, style: .unicode), symbol(for: maneuver, style: .emoji)]
        }
    }

    static func symbol(for maneuver: NavigationManeuverKind, style: NavigationArrowStyle) -> String {
        switch style {
        case .textOnly:
            return ""
        case .emoji:
            switch maneuver {
            case .straight: return "⬆️"
            case .left: return "⬅️"
            case .right: return "➡️"
            case .slightLeft: return "↖️"
            case .slightRight: return "↗️"
            case .uTurnLeft: return "↩️"
            case .uTurnRight: return "↪️"
            case .roundabout: return "🔄"
            case .roundaboutExit: return "↗️"
            case .navigationStarted: return "🧭"
            case .arrival: return "🏁"
            }
        case .unicode:
            switch maneuver {
            case .straight: return "↑"
            case .left: return "←"
            case .right: return "→"
            case .slightLeft: return "↖"
            case .slightRight: return "↗"
            case .uTurnLeft: return "↶"
            case .uTurnRight: return "↷"
            case .roundabout: return "⟳"
            case .roundaboutExit: return "↗"
            case .navigationStarted: return "▶"
            case .arrival: return "◎"
            }
        case .decorative:
            switch maneuver {
            case .straight: return "⬆"
            case .left: return "⬅"
            case .right: return "➜"
            case .slightLeft: return "⬉"
            case .slightRight: return "⬈"
            case .uTurnLeft: return "⤺"
            case .uTurnRight: return "⤻"
            case .roundabout: return "⤾"
            case .roundaboutExit: return "⬈"
            case .navigationStarted: return "▶"
            case .arrival: return "★"
            }
        }
    }

    /// Formats exact Unicode scalar code points (e.g. "U+2192") without stripping variation selectors.
    static func codePoints(of string: String) -> String {
        string.unicodeScalars.map { String(format: "U+%04X", $0.value) }.joined(separator: " ")
    }

    /// Truncates a string to at most `maxUTF8Bytes` without ever splitting a Unicode grapheme cluster
    /// or multi-byte UTF-8 sequence (preserving variation selectors and Vietnamese diacritics).
    static func truncateUTF8PreservingGraphemes(_ text: String, maxUTF8Bytes: Int) -> String {
        guard maxUTF8Bytes > 0, text.utf8.count > maxUTF8Bytes else { return text }
        var result = ""
        var usedBytes = 0
        for ch in text {
            let chBytes = String(ch).utf8.count
            if usedBytes + chBytes > maxUTF8Bytes {
                break
            }
            result.append(ch)
            usedBytes += chBytes
        }
        return result
    }
}

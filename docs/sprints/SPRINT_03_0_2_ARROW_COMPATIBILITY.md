# Sprint 3.0.2 — Smartwatch Arrow Compatibility Specification & Matrix

**Target Smartwatch:** Xiaomi Redmi Watch 5 Active  
**Default Style:** `Emoji Arrow` (preserved until physical compatibility results finalize default mapping)

## 1. Implementation Summary
- **Centralized Registry:** [NavigationArrowStyle.swift](file:///D:/Project/mi_watch_5_active_navigation/freeband-extended/ios/Freeband/UI/Navigation/NavigationArrowStyle.swift) (`NavigationArrowStyle`, `NavigationManeuverKind`, `NavigationArrowRegistry`).
- **Formatter:** [WatchNavigationAlertEngine.swift](file:///D:/Project/mi_watch_5_active_navigation/freeband-extended/ios/Freeband/UI/Navigation/WatchNavigationAlertEngine.swift) (`WatchNotificationFormatter.formatTurn` & `formatPreviewOrTest`, with grapheme-safe UTF-8 truncation and neutral fallback for unknown maneuvers).
- **Settings & Test UI:** [NavigationAlertSettingsView.swift](file:///D:/Project/mi_watch_5_active_navigation/freeband-extended/ios/Freeband/UI/Settings/NavigationAlertSettingsView.swift), wired via [SettingsView.swift](file:///D:/Project/mi_watch_5_active_navigation/freeband-extended/ios/Freeband/UI/Settings/SettingsView.swift) and [Navigation.swift](file:///D:/Project/mi_watch_5_active_navigation/freeband-extended/ios/Freeband/UI/Common/Navigation.swift).

## 2. Candidate Arrow Mapping & Physical Compatibility Matrix

| Maneuver | Emoji Arrow | Code Points | Unicode Arrow | Code Points | Decorative Arrow | Code Points | Watch Status |
|---|---|---|---|---|---|---|---|
| Đi thẳng | ⬆️ | `U+2B06 U+FE0F` | ↑ | `U+2191` | ⬆ | `U+2B06` | `NOT TESTED` |
| Rẽ trái | ⬅️ | `U+2B05 U+FE0F` | ← | `U+2190` | ⬅ | `U+2B05` | `NOT TESTED` |
| Rẽ phải | ➡️ | `U+27A1 U+FE0F` | → | `U+2192` | ➜ | `U+279C` | `NOT TESTED` |
| Chếch trái | ↖️ | `U+2196 U+FE0F` | ↖ | `U+2196` | ⬉ | `U+2B09` | `NOT TESTED` |
| Chếch phải | ↗️ | `U+2197 U+FE0F` | ↗ | `U+2197` | ⬈ | `U+2B08` | `NOT TESTED` |
| Quay đầu trái | ↩️ | `U+21A9 U+FE0F` | ↶ | `U+21B6` | ⤺ | `U+293A` | `NOT TESTED` |
| Quay đầu phải | ↪️ | `U+21AA U+FE0F` | ↷ | `U+21B7` | ⤻ | `U+293B` | `NOT TESTED` |
| Vào vòng xoay | 🔄 | `U+1F504` | ⟳ | `U+27F3` | ⤾ | `U+293E` | `NOT TESTED` |
| Đến nơi | 🏁 | `U+1F3C1` | ◎ | `U+25CE` | ★ | `U+2605` | `NOT TESTED` |

### Right-Arrow Comparison Candidates
| Label | Char | Code Points | Watch Status |
|---|---|---|---|
| Emoji VS16 | ➡️ | `U+27A1 U+FE0F` | `NOT TESTED` |
| Text 27A1 | ➡ | `U+27A1` | `NOT TESTED` |
| Unicode 2192 | → | `U+2192` | `NOT TESTED` |
| Decorative 279C | ➜ | `U+279C` | `NOT TESTED` |

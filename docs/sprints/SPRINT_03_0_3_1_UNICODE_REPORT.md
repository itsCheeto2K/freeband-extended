# Sprint 3.0.3.1 — Hybrid Arrow Compatibility & Unicode Report

**Baseline Commit:** `9ca3b19`  
**Global Default Style:** `NavigationArrowStyle.unicode` (`Unicode Arrow`)  
**Target Devices:** iPhone 11 (iOS 17+) + Xiaomi Redmi Watch 5 Active  

---

## 1. Hybrid Arrow Mapping Architecture
- **[NavigationArrowStyle.swift](file:///D:/Project/mi_watch_5_active_navigation/freeband-extended/ios/Freeband/UI/Navigation/NavigationArrowStyle.swift):**
  - Added `ManeuverGlyphOverrideMode` (`.auto`, `.unicode`, `.emoji`, `.textOnly`, `.customSymbol`) and `ManeuverGlyphConfiguration` persisted in `UserDefaults` (`"freeband.watch.maneuverOverrides"`).
  - `NavigationArrowRegistry.resolvedSymbol(for:globalStyle:overrides:)` resolves per-maneuver overrides with precedence over the global `.unicode` style.
- **[WatchNavigationAlertEngine.swift](file:///D:/Project/mi_watch_5_active_navigation/freeband-extended/ios/Freeband/UI/Navigation/WatchNavigationAlertEngine.swift):** Uses `resolvedSymbol` in both `parseInstruction` and `formatPreviewOrTest`.
- **[NavigationCoordinator.swift](file:///D:/Project/mi_watch_5_active_navigation/freeband-extended/ios/Freeband/UI/Navigation/NavigationCoordinator.swift):** Uses `resolvedSymbol` for `.navigationStarted` and `.arrival` session events.

## 2. Candidate Compatibility Matrix

| Maneuver | Primary (Unicode) | Candidate Fallbacks | Code Points | Watch Status |
|---|---|---|---|---|
| Straight | ↑ | — | `U+2191` | Verified compatible by user (Unicode) |
| Left | ← | — | `U+2190` | Verified compatible by user (Unicode) |
| Right | → | — | `U+2192` | Verified compatible by user (Unicode) |
| Slight Left | ↖ | — | `U+2196` | Verified compatible by user (Unicode) |
| Slight Right | ↗ | — | `U+2197` | Verified compatible by user (Unicode) |
| U-turn Left | ↶ (FAIL on watch) | 🔙, ↩️, ⬅️, Text Only | `U+21B6`, `U+1F519`, `U+21A9 U+FE0F`, `U+2B05 U+FE0F` | `NOT TESTED` (candidates) |
| U-turn Right | ↷ (FAIL on watch) | 🔙, ↪️, ➡️, Text Only | `U+21B7`, `U+1F519`, `U+21AA U+FE0F`, `U+27A1 U+FE0F` | `NOT TESTED` (candidates) |
| Roundabout Entry | ⟳ (FAIL on watch) | 🔄, 🔃 | `U+27F3`, `U+1F504`, `U+1F503` | `NOT TESTED` (candidates) |
| Roundabout Exit | ↗ | 🔄 | `U+2197`, `U+1F504` | `NOT TESTED` |
| Navigation Started | ▶ (FAIL on watch) | ▶️, 🚦, 🧭 | `U+25B6`, `U+25B6 U+FE0F`, `U+1F6A6`, `U+1F9ED` | `NOT TESTED` (candidates) |
| Destination Arrival | ◎ | — | `U+25CE` | `NOT TESTED` |

## 3. Settings UI Additions
- **[NavigationAlertSettingsView.swift](file:///D:/Project/mi_watch_5_active_navigation/freeband-extended/ios/Freeband/UI/Settings/NavigationAlertSettingsView.swift):**
  - Added **Tùy chỉnh từng hướng (Hybrid)** allowing per-maneuver selection (`Tự động`, `Unicode`, `Emoji`, `Text Only`, or any candidate symbol).
  - Added **Kiểm thử ký tự thay thế (Hybrid Matrix)** in Mode B for `uTurnLeft`, `uTurnRight`, `roundabout`, `roundaboutExit`, and `navigationStarted`, included in **Sao chép kết quả kiểm thử**.

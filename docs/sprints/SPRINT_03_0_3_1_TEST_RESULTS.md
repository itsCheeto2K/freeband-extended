# Sprint 3.0.3.1 — Automated Test & CI Build Results

## 1. Automated Swift Regression Tests (`ios/tests/navigation/main.swift`)
- Compiled and executed in GitHub Actions `build-ipa` job (`Run Swift navigation tests`) directly against:
  - `NavigationArrowStyle.swift`
  - `RouteMapMatcher.swift`
  - `NavigationDiagnosticsLogger.swift`
  - `WatchNavigationAlertEngine.swift`
- **Coverage:**
  - All 11 `NavigationManeuverKind` mappings & Unicode code points
  - Hybrid per-maneuver overrides (`customSymbol`, `textOnly`) taking precedence over global `.unicode`
  - Candidate glyphs (`🔙`, `↩️`, `🔄`, `🔃`, `▶️`, `🚦`, `🧭`) & VS16 preservation
  - Grapheme-safe UTF-8 truncation (`truncateUTF8PreservingGraphemes`)
  - BLE queue-aware transaction invariants & rerouting episode isolation
- **CI Execution Status:** See `SPRINT_03_0_3_1_FINAL_VERIFICATION.md` and delivery summary for exact commit SHA, workflow run URL, and job completion status.

## 2. Physical Device Verification
- **iPhone 11 + Xiaomi Redmi Watch 5 Active:** `PENDING` (all replacement candidate glyphs remain `NOT TESTED` until confirmed by the user on the watch).

# Sprint 3.0.2 — Final Verification & Smartwatch Arrow Compatibility

**Baseline Commit:** `d58ed38`  
**Target Devices:** iPhone 11 (`414 × 896 pt`, iOS 17+) + Xiaomi Redmi Watch 5 Active  

## 1. Background Location & Bluetooth Capability Audit
- `ios/project.yml` (`Info.plist` properties):
  - `NSLocationWhenInUseUsageDescription`: present.
  - `NSBluetoothAlwaysUsageDescription`: present.
  - `UIBackgroundModes`: `[bluetooth-central, audio, fetch, location]`.
  - `UIRequiredDeviceCapabilities`: `[bluetooth-le]`.
- `NavigationLocationManager.setActiveNavigation(true, ...)` enables `kCLLocationAccuracyBestForNavigation`, `pausesLocationUpdatesAutomatically = false`, and `allowsBackgroundLocationUpdates = true`, restoring lower-power defaults when navigation ends.

## 2. Automated Test Coverage & Limitations
- **Covered directly by Swift CI (`ios/tests/navigation/main.swift`):**
  - `RouteGeometryIndex` (parallel roads, low-speed course, U-turn loops, intentional deviation)
  - `LocationJumpValidator` (duplicate timestamps, jumps, >15s outage recovery)
  - `WatchNavigationAlertEngine` & `WatchNotificationFormatter` (milestones, deduplication, maneuver completion, reroute revision isolation)
  - `NavigationArrowStyle` & `NavigationArrowRegistry` (all 4 styles, all 9 maneuvers, Unicode code points, VS16 preservation, grapheme-safe UTF-8 truncation, unknown fallback, UserDefaults persistence, test isolation)
  - `NavigationDiagnosticsLogger` (critical vs GPS sample ring-buffer separation)
- **Not covered by headless Swift CI:** `NavigationCoordinator` end-to-end runtime integration with `SwiftData` (`Band`), `AppModel`, live `MKDirections`, and physical BLE transport (verified via full Xcode IPA build + physical device test plan).

## 3. Diagnostic Export Availability
- Opt-in `NavigationDiagnosticsLogger` (`@AppStorage("freeband.nav.diagnosticsEnabled")`, off by default) retains up to 300 critical lifecycle events and 200 sampled GPS events (~10 minutes of 3s-sampled GPS history), exportable locally via `exportText()`.

## 4. Retained Known Limitations
- Narrow parallel alleys (10–30 m) remain challenging when GPS accuracy degrades or course is unavailable.
- Medium-confidence route progression may advance maneuvers under moderate lateral noise.
- Premature arrival edge cases near loops depend on `MKRoute` geometry accuracy.
- MiAuth BLE provides dispatch/session completion callbacks only — no smartwatch screen-rendering acknowledgment.

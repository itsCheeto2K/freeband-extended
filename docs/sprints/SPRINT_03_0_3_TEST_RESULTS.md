# Sprint 3.0.3 — Automated Test & CI Build Results

## 1. Automated Swift Regression Tests (`ios/tests/navigation/main.swift`)
- Compiled and executed in GitHub Actions `build-ipa` job (`Run Swift navigation tests`) directly against:
  - `NavigationArrowStyle.swift`
  - `RouteMapMatcher.swift`
  - `NavigationDiagnosticsLogger.swift`
  - `WatchNavigationAlertEngine.swift`
- **New Sprint 3.0.3 Cases Added:**
  - Rerouting episode isolation (`routeRevisionID` increment, `maneuverStates` reset to `.pending`)
  - Post-reroute `RouteGeometryIndex` position reacquisition (`distanceAlongActiveRoute > 0`)
  - First maneuver resumption on replacement route revision
  - Stale candidate rejection from obsolete `routeRevisionID`
- **Actual CI Status:** Triggered on final Sprint 3.0.3 commit push; see delivery summary for exact commit SHA, workflow run URL, and job status.

## 2. Physical Device Verification
- **iPhone 11 + Xiaomi Redmi Watch 5 Active:** `PENDING` (see `SPRINT_03_0_3_MANUAL_TEST_PLAN.md`).

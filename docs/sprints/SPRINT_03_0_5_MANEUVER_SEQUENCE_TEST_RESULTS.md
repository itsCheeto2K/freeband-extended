# Sprint 3.0.5 P0 Addendum — Maneuver Sequence Test Results

## 1. Production Swift Regression Suite (`ios/tests/navigation/main.swift`)
- Compiled directly against `ManeuverSequenceController.swift`, `WatchNavigationAlertEngine.swift`, `RouteMapMatcher.swift`, `NavigationRouteSimulator.swift`, `NavigationArrowStyle.swift`, `NavigationDiagnosticsLogger.swift`.
- **Verified Deterministic Scenarios:**
  - `Road A -> 200m -> Alley B (20m) -> Road C (30m) -> Road D`: fires `[1, 2, 3, 4]` in strict chronological order with zero skipped short alleys.
  - Single medium-confidence drift spike past intersection: blocked (`activeIndex` stays `1`); sustained 2nd sample advances cleanly.
  - `ChronologicalPendingAlert`: future maneuver `step 2` (`NEAR`) blocked from overwriting active `step 1` (`EARLY`); same-step `NEAR` supersedes `EARLY`.
- **CI Execution Status:** Triggered on final commit push in `.github/workflows/build-ipa.yml`.

## 2. Physical Device Acceptance
- **iPhone 11 + Xiaomi Redmi Watch 5 Active:** `PENDING` (see `SPRINT_03_0_5_MANUAL_TEST_PLAN.md`).

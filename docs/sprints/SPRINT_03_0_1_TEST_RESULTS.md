# Sprint 3.0.1 — Automated Test & Build Results

**Host Environment:** Windows 11 (PowerShell 5.1) — no local Xcode, macOS, iOS Simulator, or Swift toolchain.

## 1. GPS Replay Swift Test Harness
- **File:** [ios/tests/navigation/main.swift](file:///D:/Project/mi_watch_5_active_navigation/freeband-extended/ios/tests/navigation/main.swift)
- **Covered Scenarios:**
  - Straight road with lateral noise & perpendicular alley heading penalty
  - Physically implausible GPS jump rejection
  - Consecutive turns & closely spaced maneuver boundary skips
  - Alert threshold crossing (`65m -> 35m` triggers `50m`) and deduplication
  - Reroute revision isolation
- **Execution Status:** `NOT RUN` (requires macOS / Swift toolchain).

## 2. GitHub Actions iOS Build (`build-ipa.yml`)
- **Final Sprint 3.0.1 Commit Build:** Triggered on push; see run URL in final delivery response.

## 3. Physical Device Verification
- **Status:** `PENDING` — neither `BUG-NAV-001` nor `BUG-NAV-002` is marked fully resolved until verified on physical iPhone 11 + Xiaomi Redmi Watch 5 Active per `SPRINT_03_0_1_MANUAL_TEST_PLAN.md`.

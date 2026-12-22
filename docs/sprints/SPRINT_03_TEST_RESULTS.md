# Sprint 3 — Test Results

**Host Environment:** Windows 11 (PowerShell 5.1) — no local Xcode, macOS, iOS Simulator, or Swift toolchain.

## 1. Automated Swift Logic Tests
- **File:** [ios/tests/navigation/main.swift](file:///D:/Project/mi_watch_5_active_navigation/freeband-extended/ios/tests/navigation/main.swift)
- **Covered Invariants:**
  - Segment-projection hit-testing distance (`MKMapPoint` point-to-segment)
  - Out-of-order request generation guard
  - Origin mismatch > 300 m threshold check
  - Share journey endpoint/disclaimer formatting
- **Execution Status:** `NOT RUN` (requires macOS / Swift toolchain).

## 2. GitHub Actions iOS Build (`build-ipa.yml`)
- **Prior Baseline Build (`2122a1f`):** `success` (Run `#50802913438`)
- **Final Sprint 3 Commit Build:** Triggered on push; check final run URL reported in delivery message.

## 3. Simulator / Physical Device Matrix
- **iPhone 11 (`414 × 896 pt`) + Redmi Watch 5 Active:** `PENDING` (manual verification required; see `SPRINT_03_MANUAL_TEST_PLAN.md`).
- **Sprint 2 Outstanding Pending Tests (retained NOT FROZEN):** `TC-25` (Category Search), `TC-31` (Google Maps route URL import), `TC-37` (Invalid coordinates), `TC-38` (Share Extension), `TC-39` (Share Extension when app closed).

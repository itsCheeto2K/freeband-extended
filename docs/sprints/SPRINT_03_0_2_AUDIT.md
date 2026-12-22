# Sprint 3.0.2 — Navigation Reliability Hardening Audit

**Baseline Commit:** `40a6155`  
**Target Devices:** iPhone 11 (`414 × 896 pt`, iOS 17+) + Xiaomi Redmi Watch 5 Active

## 1. Map Matching Audit (`RouteMapMatcher.swift`)
- **Metric Units & Zero-Length Segments:** `RouteGeometryIndex.init` computes segment lengths using `CLLocation.distance(from:)` and skips segments $\le 0.2\text{ m}$.
- **Course Validity:** `hasValidCourse` enforces `course >= 0`, `courseAccuracy in 0...45`, and `speed >= 1.5 m/s` (~5.4 km/h), ensuring stationary or low-speed GPS noise never corrupts segment selection.
- **Ambiguity / Best vs. Second-Best:** Added `scoreMarginToSecondBest` between distinct segments ($> 35\text{ m}$ apart along route). When margin $< 0.35$, `.high` downgrades to `.medium` (or `.low` when course is unavailable).
- **Confidence Gating:** Only `.high` and `.medium` confidence update `displayedUserCoordinate` and `distanceAlongActiveRoute`. `.low` falls back to validated GPS and blocks maneuver advancement. Note: confidence tiers are heuristic geometric thresholds, not calibrated probabilities.

## 2. Off-Route Detection Audit (`NavigationCoordinator.swift`)
- **Previous Gap:** Relied on fixed 50m / 3-sample count without elapsed time, course divergence, or stationary drift protection.
- **Hardened Rule:**
  - Walking base threshold `35 m`, driving/transit `50 m`, scaled by `max(base, horizontalAccuracy * 1.4)`.
  - Stationary GPS drift guard: samples with `speed < 0.6 m/s` and `crossTrack < offRouteLimit * 1.5` do not advance `offRouteCount`.
  - Requires sustained deviation: `offRouteCount >= 3 && sustained >= 4.0s`, or `offRouteCount >= 2 && sustained >= 3.0s && courseDiverged (> 65°) && crossTrack > offRouteLimit * 1.2`.

## 3. GPS Validation Audit (`NavigationLocationManager.swift`, `RouteMapMatcher.swift`)
- Rejects `horizontalAccuracy < 0`, stale samples (`age > 15s` active / `60s` idle), and future timestamps (`age < -5s`).
- `LocationJumpValidator` rejects duplicate/out-of-order timestamps (`dt <= 0`) and applies transport-specific max speed (`15 m/s` walking, `65 m/s` driving/transit), while allowing clean recovery after GPS signal outages (`dt > 15s`).

## 4. Maneuver Progression & Arrival (`NavigationCoordinator.swift`)
- Fixed `maneuverPassMeters` (15m) could skip closely spaced turns ($5\text{–}15\text{ m}$ apart). Replaced with `adaptivePass = min(15.0, max(3.0, gapToNext * 0.45))`.
- False arrival prevented: requires `distToDest <= 35m` **and** `remAlong <= 120m` (or short route $\le 150\text{ m}$).

## 5. Smartwatch Notification & Diagnostics (`WatchNavigationAlertEngine.swift`, `NavigationDiagnosticsLogger.swift`)
- Bounded retry (`maxPendingRetries = 3`) with revalidation of `sessionID`, `routeRevisionID`, `stepIndex >= currentStepIndex`, and `state != .completed`.
- `handleLinkPhaseChange` distinguishes `DISPATCH_STARTED`, `DISPATCH_COMPLETED`, and `DISPATCH_FAILED` without claiming watch-UI delivery acknowledgment (unsupported by MiAuth BLE).
- Diagnostics separated into `criticalEvents` (300) and sampled `gpsSamples` (200, 3s interval) so 15–30 min trips retain all lifecycle records.

# Sprint 3.0.1 — Root Cause Investigation

**Baseline Commit:** `c81679f`  
**Target Devices:** iPhone 11 (`414 × 896 pt`, iOS 17+) + Xiaomi Redmi Watch 5 Active

---

## 1. BUG-NAV-001 — GPS Positioning Drift & Alley Snapping

### Observed Symptoms
- While traveling along a straight road, the displayed blue dot drifted left/right and occasionally appeared inside an adjacent alley.

### Root Causes Found in Source Code
1. **Unmatched Raw GPS Display (`NavigationMapView.swift:103-112`):**
   - `UserLocationMarker` rendered `location.lastLocation.coordinate` directly during `.activeNavigation`, with zero route-constrained map matching or segment projection.
2. **Suboptimal `CLLocationManager` Navigation Configuration (`NavigationLocationManager.swift:201-208`):**
   - `manager.desiredAccuracy` remained `kCLLocationAccuracyBest` instead of `kCLLocationAccuracyBestForNavigation`.
   - `manager.activityType` remained `.other` instead of `.automotiveNavigation` / `.fitness`.
   - `manager.pausesLocationUpdatesAutomatically` remained `true` and `manager.allowsBackgroundLocationUpdates` was never enabled during active navigation.
3. **No Physical Jump / Stale Sample Filtering (`NavigationLocationManager.swift:247-255`):**
   - `didUpdateLocations` only checked `latest.horizontalAccuracy >= 0` and accepted stale or physically implausible multipath jumps.
4. **Vertex-Only Distance Check (`NavigationCoordinator.swift:562-570, 919-931`):**
   - `minimumDistance(from:to:)` sampled strided vertices rather than projected segments and did not incorporate `horizontalAccuracy` into off-route tolerance.

---

## 2. BUG-NAV-002 — Missing Smartwatch Maneuver Notifications (Turn 2+)

### Observed Symptoms
- Start notification: received.
- First turn notification: received.
- Subsequent turn notifications (2nd+): NOT received.
- Arrival notification: received.

### Root Causes Found in Source Code
1. **Stale Distance Passed After Step Advance (`NavigationCoordinator.swift:533-555`):**
   - `updateProgress` computed `distToStepEnd` for `steps[clamped]`, incremented `currentStepIndex` if `distToStepEnd < 28m`, and then evaluated `alertEngine.evaluateTurn` for `steps[activeIdx]` while **still passing the old step's `distToStepEnd` (< 28m)**.
2. **Euclidean Radius Lockup on Boundary Skips (`NavigationCoordinator.swift:536-540`):**
   - Step advancement required straight-line distance `< 28m` to `step.polyline`'s endpoint. At normal driving speeds (10–15 m/s) or with lateral GPS drift, GPS updates frequently stepped across the 28m radius without ever falling inside `< 28m`, leaving `currentStepIndex` permanently stuck on the first turn until `distToDest <= 35m` triggered arrival.
3. **Premature Deduplication & Dropped Alerts on `BLE_BUSY` (`WatchNavigationAlertEngine.swift:199-215`, `NavigationCoordinator.swift:628-634`):**
   - `evaluateTurn` inserted `firedMilestoneKeys` **before** `sendWatchAlert` ran. When `AppModel.notify` was still connecting/authenticating from the previous alert (`model.link.phase.isBusy == true`), `sendWatchAlert` dropped the alert (`"Đồng hồ đang bận"`), and `evaluateTurn` never re-emitted it.
4. **Step Array Indexing Mismatch (`NavigationCoordinator.swift:158-167`):**
   - `currentStep` / `nextStep` indexed `activeRoute?.steps` while `updateProgress` indexed `route.steps.filter { !$0.instructions.isEmpty }`.

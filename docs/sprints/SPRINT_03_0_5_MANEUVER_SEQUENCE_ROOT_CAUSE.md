# Sprint 3.0.5 P0 Addendum — Maneuver Sequence Root Cause Investigation

**Baseline Commit:** `08ca315`  
**Symptom:** When consecutive maneuvers are ~200m apart or include short 20–30m alleys, the app occasionally skipped an earlier maneuver and notified for a later road.

## Confirmed Root Causes in Production Source

1. **`StepAnchor` Collision at `i == 0` (`NavigationCoordinator.swift:921`):**
   - `let triggerAlong = (i == 0) ? endAlong : startAlong` placed `anchors[0]` at `endAlong[0]`, which equals `startAlong[1] == anchors[1].triggerAlongRoute` (zero gap).
   - When `steps[0]` was not matched by the narrow `isDepartureStep` filter, `currentStepIndex` started at `0`. Passing `endAlong[0] + 15m` completed `step 0` and immediately caused `step 1` (especially short 20–30m alleys) to satisfy `progress >= startAlong[1] + adaptivePass` in the same `while` loop, jumping straight to `step 2`.
2. **Single-Sample Medium-Confidence Intersection Drift (`NavigationCoordinator.swift:627-642`):**
   - `distanceAlongActiveRoute = max(distanceAlongActiveRoute, matchResult.distanceAlongRoute)` permanently ratcheted progress forward on a single medium-confidence intersection projection, consuming the active maneuver prematurely.
3. **Priority-Only Queue Overwrite (`NavigationCoordinator.swift:1124-1131`):**
   - `pendingWatchAlert` compared only `WatchNotificationPriority`, allowing a future maneuver's higher-priority alert to overwrite a still-actionable current maneuver's early alert.
4. **Incomplete Non-Turn Departure Filter (`NavigationCoordinator.swift:945`):**
   - `isDepartureStep` missed `"continue"`, `"tiếp tục"`, `"đi thẳng"`, `"theo "`.

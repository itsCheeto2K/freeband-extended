# Sprint 3.0.1 — Implementation Report

**Baseline Commit:** `c81679f`  
**Provider:** Native Apple MapKit (`MKDirections`) + CoreLocation (`CLLocationManager`).

---

## 1. Map Matching & GPS Validation (`BUG-NAV-001`)

- **New File:** [RouteMapMatcher.swift](file:///D:/Project/mi_watch_5_active_navigation/freeband-extended/ios/Freeband/UI/Navigation/RouteMapMatcher.swift)
- **Separated Representations:**
  - `NavigationLocationManager.rawLocation`: unmodified CoreLocation sample.
  - `NavigationLocationManager.lastLocation`: validated sample (rejects `horizontalAccuracy < 0`, age > 15s in active nav, and physically implausible jumps where `distance > 65 * dt + acc1 + acc2`).
  - `NavigationCoordinator.displayedUserCoordinate`: confidence-gated matched coordinate (`.high` / `.medium` → projected segment point; `.low` → raw validated coordinate).
  - `NavigationCoordinator.distanceAlongActiveRoute`: cumulative meters along the route polyline.
- **Mathematical Formulation (`RouteGeometryIndex.match`):**
  For each polyline segment $i$ with endpoints $A_i, B_i$, length $L_i$, cumulative start $S_i$, and bearing $\theta_i$:
  - Projection factor: $t = \mathrm{clamp}\left(\frac{(P - A_i)\cdot(B_i - A_i)}{\|B_i - A_i\|^2}, 0, 1\right)$
  - Cross-track distance: $d_\perp = \mathrm{distance}(P, \mathrm{proj}_i)$
  - Normalized score:
    $$\mathrm{score}_i = \frac{d_\perp}{\max(\sigma_{\mathrm{GPS}}, 15)} + w_{\mathrm{heading}}(|\Delta(\text{course}, \theta_i)|) + w_{\mathrm{continuity}}(S_i + t L_i - s_{\mathrm{prev}})$$
  - Heading penalty (`+3.5` for $>110^\circ$, `+1.6` for $>55^\circ$) prevents snapping to perpendicular alleys or opposite lanes.
  - Monotonic continuity penalty prevents backward jumps ($<-25\text{ m}$) or loop teleportation.
- **Location Manager Lifecycle (`NavigationLocationManager.swift`):**
  - `setActiveNavigation(true, transportMode:)`: sets `kCLLocationAccuracyBestForNavigation`, `.automotiveNavigation`/`.fitness`, `pausesLocationUpdatesAutomatically = false`, `allowsBackgroundLocationUpdates = true`. Restores lower-power defaults when navigation ends.
- **Independent Off-Route Detection:**
  - Uses raw GPS `crossTrackDistance > max(50m, horizontalAccuracy * 1.4)` for 3 consecutive valid samples before `triggerReroute`.

---

## 2. Maneuver Progression & Smartwatch Alerts (`BUG-NAV-002`)

- **Distance-Along-Route Progression (`NavigationCoordinator.swift`):**
  - `configureActiveRoute(_:)` precomputes `StepAnchor` (`startAlongRoute`, `endAlongRoute`, `triggerAlongRoute`) for each non-empty `MKRoute.Step`.
  - `while` loop advances `currentStepIndex` whenever `distanceAlongActiveRoute >= triggerAlongRoute + 15m`, marking completed maneuvers and immediately computing `distanceToNextTurn` for the *next* maneuver.
- **Per-Maneuver State Machine (`WatchNavigationAlertEngine.swift`):**
  - `PENDING` → `EARLY_ALERT_SENT` → `NEAR_ALERT_SENT` → `COMPLETED`.
  - Deduplication key: `(sessionID, routeRevisionID, stepIndex, milestoneMeters, stage)`.
  - Marks dispatched keys ONLY via `confirmDispatched(_:)` after BLE dispatch starts.
  - Restores verified arrow emojis (`➡️`, `⬅️`, `↖️`, `↗️`, `↩️`, `🔄`, `⬆️`, `🏁`) in 3-line format without fabricating road names.
- **Pending Alert Queue (`NavigationCoordinator.swift` + `NavigationMapView.swift`):**
  - Queues the latest urgent alert in `pendingWatchAlert` when `model.link.phase.isBusy == true` and flushes automatically when `model.link.phase.isBusy` becomes `false` (discarded if maneuver completes or route reroutes).
- **Opt-In Diagnostic Logger (`NavigationDiagnosticsLogger.swift`):**
  - Off by default (`@AppStorage("freeband.nav.diagnosticsEnabled")`), ring-buffered (400 events), local export only, explicit suppression codes (`DUPLICATE_ALERT`, `MANEUVER_COMPLETED`, `INVALID_LOCATION`, `BLUETOOTH_DISCONNECTED`, `BLE_BUSY`, `PREVIEW_MODE`).

---

## 3. Files Modified / Created

- [RouteMapMatcher.swift](file:///D:/Project/mi_watch_5_active_navigation/freeband-extended/ios/Freeband/UI/Navigation/RouteMapMatcher.swift) (new)
- [NavigationDiagnosticsLogger.swift](file:///D:/Project/mi_watch_5_active_navigation/freeband-extended/ios/Freeband/UI/Navigation/NavigationDiagnosticsLogger.swift) (new)
- [NavigationLocationManager.swift](file:///D:/Project/mi_watch_5_active_navigation/freeband-extended/ios/Freeband/UI/Navigation/NavigationLocationManager.swift)
- [WatchNavigationAlertEngine.swift](file:///D:/Project/mi_watch_5_active_navigation/freeband-extended/ios/Freeband/UI/Navigation/WatchNavigationAlertEngine.swift)
- [NavigationCoordinator.swift](file:///D:/Project/mi_watch_5_active_navigation/freeband-extended/ios/Freeband/UI/Navigation/NavigationCoordinator.swift)
- [NavigationMapView.swift](file:///D:/Project/mi_watch_5_active_navigation/freeband-extended/ios/Freeband/UI/Navigation/NavigationMapView.swift)
- [ios/tests/navigation/main.swift](file:///D:/Project/mi_watch_5_active_navigation/freeband-extended/ios/tests/navigation/main.swift)

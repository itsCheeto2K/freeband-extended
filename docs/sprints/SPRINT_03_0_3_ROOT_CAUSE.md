# Sprint 3.0.3 — Root Cause Investigation (`BUG-BLE-003` & `BUG-NAV-003`)

**Baseline Commit:** `b68fd7d`  
**Target Devices:** iPhone 11 (`414 × 896 pt`, iOS 17+) + Xiaomi Redmi Watch 5 Active  

---

## 1. `BUG-BLE-003` — Persistent Watch Busy (`"Đồng hồ đang bận"`)

### Did Sign Removal Contribute?
- **No.** Git history (`4b9597c`, `8a8586c`, `2122a1f`) shows only Today/Sleep/Trends UI and automatic health-sync triggers were removed. Device-level MiAuth credentials (`Band.keys`, `KeyStore`, `MiAuth`, and `OnboardingView` key import from Mi Fitness) remained intact.

### Confirmed Root Causes in `BandLink.swift` & `AppModel.swift`
1. **Destructive Teardown of Live `.hold` Session (`BandLink.swift:310-321`, `AppModel.swift:128-131`):**
   - `AppModel.notify` called `start(band, .send([cmd]))`.
   - Even when Stay Connected was active and authenticated (`purpose == .hold`, `authed == true`, `peripheral.state == .connected`), `BandLink.start` called `endHold()` → disconnected peripheral → waited `1.0s` → scanned/reconnected → ran full MiAuth handshake → sent 1 command → waited `2.0s` (`after(2.0)`) + `0.4s` (`finish()`) → disconnected again → called `resumeHold()` (`2.0s` delay).
   - Every single notification kept `model.link.phase.isBusy == true` for 4–25+ seconds and risked CoreBluetooth teardown/reconnect collisions leading to 25-second `.timeout` lockups.
2. **Lack of Granular BLE Transport Diagnostics:**
   - `NavigationCoordinator.sendWatchAlert` surfaced a single `"Đồng hồ đang bận"` message for any `phase.isBusy` state without distinguishing active transactions, connecting, authenticating, or recovery.

---

## 2. `BUG-NAV-003` — Infinite Rerouting Loop

### Confirmed Root Causes in `NavigationCoordinator.swift`
1. **Stale `offRouteStartTime` Retained Across Reroutes (`NavigationCoordinator.swift:839-849`):**
   - `configureActiveRoute(_:)` reset `offRouteCount = 0`, `distanceAlongActiveRoute = 0`, and `lastMatchTimestamp = nil`, **but never reset `offRouteStartTime = nil`**.
   - As a result, on the next GPS update after committing a replacement route, `sustained = timestamp.timeIntervalSince(offRouteStartTime)` immediately exceeded `4.0s` using the pre-reroute timestamp.
2. **Missing Post-Reroute Position Reacquisition & Stabilization (`NavigationCoordinator.swift:892-907`):**
   - `triggerReroute` calculated the replacement route from `userLocation` at request-start time (2–4 s stale by commit time while the user kept moving).
   - Upon commit, `configureActiveRoute` initialized `distanceAlongActiveRoute = 0` without matching the latest valid GPS location onto the new route or applying a stabilization window.
3. **Reroute Alert Overwrote `lastAlertKey` (`NavigationCoordinator.swift:881-906`):**
   - Sending `"rerouted-..."` replaced `lastAlertKey`, allowing `"offroute-..."` to re-emit on the next loop iteration.

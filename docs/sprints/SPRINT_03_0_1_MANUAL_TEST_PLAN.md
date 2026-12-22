# Sprint 3.0.1 — Physical Device Acceptance Test Plan

**Devices:** iPhone 11 (iOS 17+) + Xiaomi Redmi Watch 5 Active  
**Safety Note:** Perform all tests with a passenger or mount; never interact with the phone while driving.

## Test Scenarios

1. **Straight Road with Nearby Alleys (`BUG-NAV-001`):**
   - Drive/ride at least 500 m along a main road with perpendicular alleys.
   - Verify the Blue Dot stays on the main road polyline and does not snap into side alleys.
2. **Route with ≥ 5 Turns (`BUG-NAV-002`):**
   - Navigate a route with at least 5 maneuvers; verify **every** turn (1st, 2nd, 3rd, 4th, 5th+) delivers watch alerts in 3-line format (`50m / ➡️ Rẽ phải / <Street>`).
3. **Two Consecutive Same-Direction Turns:**
   - Verify both consecutive right (or left) turns trigger separate watch alerts.
4. **Closely Spaced Turns (< 100 m apart):**
   - Verify step index advances cleanly and does not stall on the first turn.
5. **Intentional Off-Route Deviation & Rerouting:**
   - Turn intentionally onto another street; verify reroute triggers after sustained deviation, sends `"🔄 Lộ trình mới"`, and subsequent turns on the new route fire normally.
6. **Phone Screen Locked:**
   - Lock iPhone screen during active navigation; verify GPS continues updating (`allowsBackgroundLocationUpdates = true`) and watch alerts still arrive.
7. **App in Background:**
   - Switch to another app during active navigation; verify turn alerts continue reaching Redmi Watch 5 Active.
8. **Temporary Bluetooth Disconnection:**
   - Move watch out of range briefly and reconnect; verify stale past turns are not replayed.
9. **Arrival & Session Termination:**
   - Arrive within 35 m of destination; verify `"🏁 Đã đến nơi"` arrives and `CLLocationManager` restores lower-power `.other` / `kCLLocationAccuracyBest` after stopping.
10. **Regression Spot-Check:**
    - Verify Route Preview, exact selected-route Start handoff, Search, POI Detail, Plus Code / Google Maps URL import, and Heading Cone remain smooth.

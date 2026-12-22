# Sprint 3.0.2 — Physical Device Manual Test Plan

**Devices:** iPhone 11 (iOS 17+) + Xiaomi Redmi Watch 5 Active

1. **Straight Road & Parallel Alleys:** Confirm Blue Dot stays on main road and does not snap into alleys separated by 10–30 m.
2. **Stationary Drift:** Stop for 60 s at a traffic light; confirm no false off-route reroute triggers.
3. **Closely Spaced Turns (10–25 m):** Confirm both turns advance cleanly and produce distinct watch alerts.
4. **Consecutive Same-Direction Turns:** Confirm 2 consecutive right/left turns both deliver 3-line watch alerts.
5. **U-Turn / Route Loop & False Arrival:** Pass near destination on an earlier leg or U-turn; confirm arrival does not fire prematurely.
6. **Intentional Deviation & Reroute:** Turn off-route; confirm reroute fires after ~4 s sustained deviation and new turns notify normally.
7. **Screen Locked / Background / BLE Disconnect:** Verify alerts continue with screen locked/backgrounded and stale turns are not replayed after BLE reconnect.
8. **Opt-In Diagnostic Export:** Enable diagnostics in settings/storage, complete a 15+ min trip, and verify critical step/alert/BLE events remain intact in exported log.

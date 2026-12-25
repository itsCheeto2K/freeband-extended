# Sprint 3.0.4 — Physical Device Manual Test Plan

**Devices:** iPhone 11 (iOS 17+) + Xiaomi Redmi Watch 5 Active

1. **Long Uninterrupted Segment (> 2 km):**
   - Enter a road segment > 2 km; verify **at most one** `RouteContinuationAlert` (`2.0km / ↑ Đi thẳng / <Street>`).
   - Verify no premature turn alert fires on entry, and normal `200m` / `50m` alerts fire when approaching the end of the segment.
2. **Closely Spaced Compound Turns (< 30 m apart):**
   - Navigate two turns separated by < 30 m (e.g. Right → Left); verify compound format (`80m / → Rẽ phải / Sau 20m ← Rẽ trái`), then verify the second turn still delivers its own actionable alert after completing the first turn.
3. **Locked Screen & Post-Reroute Compound Turns:**
   - Lock iPhone screen; trigger a reroute into closely spaced narrow-street turns and verify alerts arrive in chronological order with exact distance, time before maneuver, and BLE latency recorded.

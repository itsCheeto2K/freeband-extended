# Sprint 3.0.4 — Long Segments & Compound Maneuvers Specification

**Baseline Commit:** `d621b4d`  
**Target Devices:** iPhone 11 (iOS 17+) + Xiaomi Redmi Watch 5 Active  

---

## 1. Long Road Segment Handling (`RouteContinuationAlert`)
- **Eligibility:** When distance along route to the next actionable maneuver $d_{\text{next}} \ge 500\text{ m}$ (`longSegmentMinMeters = 500`) **and** $d_{\text{next}} > (\text{maxMilestone} + d_{\text{lead}} + 100\text{ m})$ so continuation never fires when a turn is imminent.
- **Format:**
  - Line 1: `formatWatchDistance(d_next)` (e.g. `2.0km`)
  - Line 2: `↑ Đi thẳng` (resolved via `NavigationArrowRegistry.resolvedSymbol(for: .straight, ...)`)
  - Line 3: Actual street name from MapKit (omitted if empty, never fabricated)
- **Deduplication:** Independent key `"\(sessionID)-rev\(routeRevisionID)-step\(stepIndex)-CONT"` in `firedContinuationKeys`. Emits at most once per eligible segment and never consumes turn `EARLY` / `NEAR` milestones.

## 2. Maneuver Lookahead & Reaction-Time Model
- `NavigationCoordinator` supplies up to 3 upcoming `ManeuverLookaheadItem`s sharing `routeRevisionID`.
- For consecutive maneuvers $i$ and $i+1$:
  $$L_{\text{next}} = \max(0, s[i+1] - s[i])$$
- Exponentially filtered speed (`0.4 * instant + 0.6 * prev`, valid range $[0.5, 35.0]\text{ m/s}$):
  $$T_{\text{next}} = \frac{L_{\text{next}}}{v_{\text{filtered}}}$$
- Lead compensation: $d_{\text{lead}} = \min(v_{\text{filtered}} \cdot \tau_{\text{latency}}, 150\text{ m})$ accounts for GPS interval, BLE write/session latency, and user reaction time.

## 3. Compound Maneuver Detection
- **Experimental Threshold:** $T_{\text{next}} \le 8.0\text{ s}$ when $v_{\text{filtered}} \ge 0.5\text{ m/s}$, or distance fallback $L_{\text{next}} \le 55.0\text{ m}$ when speed is unavailable/stationary.
- **Format:** Maximum 2 maneuvers in chronological order; line 3 prioritizes `"Sau \(formatWatchDistance(L_next)) \(nextSymbol) \(nextAction)"` over street name.
- **Non-Consumption Invariant:** Previewing maneuver $i+1$ in maneuver $i$'s compound alert **never** marks maneuver $i+1$ completed or dispatched.

## 4. Deterministic Priority Policy
1. `immediateManeuver` (rank 1)
2. `compoundManeuver` (rank 2)
3. `earlyManeuver` (rank 3)
4. `routeContinuation` (rank 4)

In `NavigationCoordinator.sendWatchAlert`, a queued lower-priority alert never overwrites a higher-priority alert, while higher-priority instructions preempt lower-priority queued alerts.

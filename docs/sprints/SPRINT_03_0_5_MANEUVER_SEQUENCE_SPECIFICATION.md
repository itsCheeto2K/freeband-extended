# Sprint 3.0.5 P0 Addendum — Strict Sequential Maneuver Specification

## 1. Strict Sequential Invariant
- Implemented in [ManeuverSequenceController.swift](file:///D:/Project/mi_watch_5_active_navigation/freeband-extended/ios/Freeband/UI/Navigation/ManeuverSequenceController.swift) and wired directly into [NavigationCoordinator.swift](file:///D:/Project/mi_watch_5_active_navigation/freeband-extended/ios/Freeband/UI/Navigation/NavigationCoordinator.swift).
- Active maneuver is always the earliest uncompleted `ActionableManeuverAnchor` (`activeIndex`).
- `i == 0` uses `startAlong` when `steps.count > 1` so `anchors[0]` and `anchors[1]` never collide at `endAlong[0] == startAlong[1]`.

## 2. Short Segment Completion Tolerance
- `completionTolerance(for: i) = min(15.0, max(3.0, gapToNext * 0.45))`.
- Single medium-confidence GPS drift samples cannot advance `activeIndex` (`mediumPassStreak >= 2` required; `.low` confidence blocks advancement).
- Genuine multi-boundary jumps are logged explicitly via `MISSED_MANEUVER` (`GPS_JUMP_PAST_SHORT_SEGMENT`).

## 3. Chronological Queue Ordering (`ChronologicalPendingAlert`)
- Future maneuver (`incoming.stepIndex > existing.stepIndex`) **never** overwrites a still-actionable earlier maneuver (`FUTURE_STEP_BLOCKED`).
- Within the same `stepIndex`, a `NEAR` alert supersedes an `EARLY` alert.
- Compound previews remain read-only (`state(for: next)` stays `.pending`).

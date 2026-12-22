# Sprint 3 — Implementation Report

**Baseline Audited Commit:** `cecbd96`  
**Prior Related Commits on `main`:** `815555d`, `71c3b8b`, `4b9597c`, `2122a1f`  
**Provider:** Native Apple MapKit (`MKDirections`) only (no Valhalla, no motorcycle mode, no external routing backend).

---

## 1. Feature ID Traceability Mapping

| Original ID | Revised Audit Classification | Stage B Status | Implementation Notes |
|---|---|---|---|
| `ROUTE-01` | `PARTIAL` → `IMPLEMENTED` | Done | Origin row tappable in `RouteEndpointPanel`; reuses `SearchOverlay` with GPS reset (`"Vị trí của bạn"`), search, saved places, coordinates, Plus Codes |
| `ROUTE-02` | `PARTIAL` → `IMPLEMENTED` | Done | Destination row tappable in `RouteEndpointPanel`; syncs `placeVM.selectedPlace` & `searchModel.selectedPlace` |
| `ROUTE-03` | `PARTIAL` → `IMPLEMENTED` | Done | Automobile / Walking / Transit selector; debounced parallel `MKDirections.calculateETA()` prefetch bounded to inactive modes; unavailable mode indicator |
| `ROUTE-04` | `IMPLEMENTED` | Preserved | Avoid Tolls & Avoid Highways toggles invalidate automobile ETA cache and refit camera |
| `ROUTE-05` | `PARTIAL` → `IMPLEMENTED` | Done | Mandatory `RouteAlternativesList` in `RoutePreviewSheet` + `MKMapPoint` segment-projection tap hit-testing on `Map` |
| `ROUTE-06` | `MISSING` → `IMPLEMENTED` | Done | `RouteSummaryView` + `RouteAlternativesList` + `RouteStepsList` (`MKRoute.steps` with neutral `"signpost.right"` fallback) |
| `ROUTE-07` | `IMPLEMENTED` (cache/camera fixed) → `IMPLEMENTED` | Done | `swapEndpoints` clears `modeETAs` / `unavailableModes` and triggers generation-tracked camera refit |
| `ROUTE-08` | `MISSING / PROVIDER-LIMITED` → `IMPLEMENTED` | Done | `RouteTimeOption` (`Bây giờ`, `Khởi hành lúc`, `Đến lúc`) mapped exclusively to `departureDate` or `arrivalDate` |
| `ROUTE-09` | `DEFERRED / CUSTOM IMPLEMENTATION REQUIRED` | Deferred (Sprint 3.1) | Multi-stop waypoints out of scope for Sprint 3 |
| `ROUTE-10` | `DEFERRED / DEPENDS ON ROUTE-09` | Deferred (Sprint 3.1) | Stop reordering out of scope for Sprint 3 |
| `ROUTE-11` | `PARTIAL` → `IMPLEMENTED` | Done | `committedRouteGeneration` + `selectedRouteID` drive `fitCameraToRoutePreview()` using measured viewport, safe area, and `endpointPanelHeight` |
| `ROUTE-12` | `PARTIAL` → `IMPLEMENTED` | Done | Native `ShareLink` in `RoutePreviewSheet` header sharing endpoints, ETA, distance, Map URL, and geometry disclaimer; `SavedTrip` preserved |

---

## 2. Root Causes Fixed

1. **Camera Race Condition (`ROUTE-11`):** `fitCameraToRoutePreview()` previously ran synchronously before async `MKDirections` completed, and used hardcoded obstruction fractions. Now `NavigationCoordinator.committedRouteGeneration` increments only when the latest valid request commits, triggering `fitCameraToRoutePreview()` with measured `mapViewportSize`, `mapSafeAreaInsets`, and `endpointPanelHeight`.
2. **Stale/Out-of-Order `MKDirections` Responses:** Added `routeRequestGeneration`, `activeDirections?.cancel()`, and `etaDirections.forEach { $0.cancel() }`. Cancelled or superseded tasks cannot overwrite `isLoadingRoutes`, `routeOptions`, `selectedRouteID`, `routeError`, or `modeETAs`.
3. **Hidden Alternate Route Unreachability (`ROUTE-05`):** Added `RouteAlternativesList` inside `RoutePreviewSheet` and `minimumSegmentDistance` tap hit-testing in `NavigationCoordinator.selectNearestRoute(to:visibleSpan:)`.
4. **Silent Origin Mismatch on Start (Navigation Handoff):** Added `isOriginFarFromUser(_:)` (> 300 m) check in `NavigationMapView` when pressing `Bắt đầu`, presenting an explicit alert to switch to GPS navigation (`startDirectNavigation`) or keep the custom preview route.

---

## 3. Files Modified

- [NavigationCoordinator.swift](file:///D:/Project/mi_watch_5_active_navigation/freeband-extended/ios/Freeband/UI/Navigation/NavigationCoordinator.swift)
- [NavigationMapView.swift](file:///D:/Project/mi_watch_5_active_navigation/freeband-extended/ios/Freeband/UI/Navigation/NavigationMapView.swift)
- [RoutePreviewComponents.swift](file:///D:/Project/mi_watch_5_active_navigation/freeband-extended/ios/Freeband/UI/Navigation/RoutePreviewComponents.swift)
- [RoutePreviewSheet.swift](file:///D:/Project/mi_watch_5_active_navigation/freeband-extended/ios/Freeband/UI/Navigation/RoutePreviewSheet.swift)
- [SearchOverlay.swift](file:///D:/Project/mi_watch_5_active_navigation/freeband-extended/ios/Freeband/UI/Navigation/SearchOverlay.swift)
- [SPRINT_03_AUDIT.md](file:///D:/Project/mi_watch_5_active_navigation/freeband-extended/docs/sprints/SPRINT_03_AUDIT.md)
- [main.swift](file:///D:/Project/mi_watch_5_active_navigation/freeband-extended/ios/tests/navigation/main.swift)

---

## 4. Verification Status Summary

- **Implemented:** `ROUTE-01`–`ROUTE-08`, `ROUTE-11`, `ROUTE-12`, Navigation Handoff guard, Request-Generation protection.
- **Build Verified:** Pending GitHub Actions run on final commit (prior commit `2122a1f` passed `Build IPA` #50802913438).
- **Automated Test Verified:** `NOT RUN` locally (Windows 11 host; no Swift/Xcode toolchain).
- **Physical Device Verified:** `PENDING` (requires iPhone 11 + Redmi Watch 5 Active runtime test).
- **Deferred:** `ROUTE-09`, `ROUTE-10` (Sprint 3.1).

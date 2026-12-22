# Sprint 3 — Stage A: Complete Route Planning Audit

**Date:** 2026-12-21  
**Branch / Commit:** `main` @ `cecbd96` (clean working tree)  
**Scope:** Stage A Source Code Audit ONLY (no code modifications, no refactoring, no GitHub push).  
**Target Device:** iPhone 11 (`414 × 896 pt`, `828 × 1792 px @2x`, top safe area `48 pt`, bottom safe area `34 pt`, portrait only).  
**Prototype Reference:** `dZe3EgrA...jfif` (3-panel Google Maps Dark Mode route planning reference: Route Preview with ETA pills, Expanded Route Preview with Transport Modes / Options / Traffic / Steps, and Walking mode preview).  
**Constraint:** Motorcycle routing / Valhalla / Hugging Face / Oracle Cloud are permanently dropped (reverted in `cecbd96`). All routing uses native Apple MapKit (`MKDirections`).

---

## 1. Executive Summary

| Status | Count | Features |
|---|---:|---|
| **IMPLEMENTED** | 2 | `ROUTE-04` (Avoid Tolls / Avoid Highways), `ROUTE-07` (Swap Origin / Destination — core swap implemented; ETA cache & camera refit addressed in Stage B) |
| **PARTIAL** | 6 | `ROUTE-01` (Origin Selection), `ROUTE-02` (Destination Editing), `ROUTE-03` (Transport Mode Switching), `ROUTE-05` (Multi-Route & Selection), `ROUTE-11` (Map Fit & Camera Sync), `ROUTE-12` (Save / Share Route) |
| **MISSING / PROVIDER-LIMITED** | 2 | `ROUTE-06` (Route Summary, Steps & ETA Comparison), `ROUTE-08` (Departure / Arrival Time — `MKDirections.Request` exposes `departureDate`/`arrivalDate`; regional/mode support varies; no historical traffic graph) |
| **DEFERRED** | 2 | `ROUTE-09` (Multi-Stop Waypoints — custom multi-leg implementation required, deferred to Sprint 3.1), `ROUTE-10` (Reorder Stops — depends on `ROUTE-09`, deferred to Sprint 3.1) |
| **UNKNOWN** | 0 | — |

> **Verification Status:** Static source inspection only (Windows host; Xcode/macOS/Simulator not available locally). Runtime behavior on iOS 17+ / iPhone 11 must be verified via GitHub Actions build + physical device test after Stage B.

### Key Findings at a Glance
1. **Strong Foundation Exists:** `NavigationCoordinator.swift`, `RoutePreviewSheet.swift`, `RoutePreviewComponents.swift`, and `NavigationMapView.swift` already implement Flow A (`enterRoutePreview` → `startNavigationFromPreview`), Flow B (`startDirectNavigation`), geometry-based route deduplication, collision-checked ETA pills, and native `.sheet` presentation.
2. **Critical Interaction Gaps:**
   - **Endpoints (`ROUTE-01`, `ROUTE-02`):** `RouteEndpointPanel` renders origin and destination as static `Text` labels; tapping them does nothing, so users cannot pick a custom origin or change the destination inside Route Preview.
   - **Route Selection (`ROUTE-05`):** `MapPolyline` has no tap handler; users can only select an alternate route by tapping its `RouteETALabel` annotation. If `computeETALabelPlacements` hides a colliding alternate pill, that route cannot be selected at all.
   - **Camera Sync (`ROUTE-11`):** `fitCameraToRoutePreview()` is called synchronously right after `enterRoutePreview(...)` *before* `MKDirections` resolves asynchronously, and is not re-triggered when `routeOptions`, `selectedRouteID`, `transportMode`, `avoidTolls`, `avoidHighways`, or `swapEndpoints` update routes.
   - **Route Steps & Comparison (`ROUTE-06`):** `RouteSummaryView` shows only the selected route's duration, distance, arrival time, and an `MKRoute.name` / recommended badge — no route comparison list and no turn-by-turn steps preview list in the `.medium` detent.
   - **Share Journey (`ROUTE-12`):** `SavedTrip` persistence ("Lưu") is implemented, but there is no Share Sheet (`ShareLink` / `UIActivityViewController`) for sharing a route/journey.
3. **MapKit API Boundaries:**
   - `MKDirections.Request` supports `.automobile`, `.walking`, `.transit`, and `.any`. **Cycling is unsupported** in Apple `MKDirections`.
   - `MKDirections.Request` accepts only a single `source` and single `destination`. Multi-stop routing (`ROUTE-09`, `ROUTE-10`) is **not natively supported** by `MKDirections` without chained multi-segment requests and custom waypoint stitching.

---

## 2. Feature Audit Matrix (`ROUTE-01` → `ROUTE-12`)

### ROUTE-01 — Origin Selection
- **Status:** `PARTIAL`
- **Existing Implementation:**
  - `NavigationCoordinator.swift:66` — `@Published var customOrigin: MapPlaceResult?` (`nil` = current GPS `"Vị trí của bạn"`).
  - `NavigationCoordinator.swift:179-192` — `enterRoutePreview(origin:destination:preferredMode:userLocation:)` accepts a `customOrigin`.
  - `NavigationCoordinator.swift:241-246` — `calculateRoutes(userLocation:)` resolves `customOrigin?.coordinate ?? userLocation?.coordinate`, showing Vietnamese error `"Cần vị trí GPS hợp lệ để tính tuyến đường."` if unavailable.
  - `NavigationMapView.swift:335` — passes `originName: nav.customOrigin?.name ?? "Vị trí của bạn"` to `RouteEndpointPanel`.
  - `RoutePreviewComponents.swift:4-51` — `RouteEndpointPanel` displays `originName` as static `Text`.
- **Gaps / Technical Debt:**
  - Origin row in `RouteEndpointPanel` is not interactive (no tap handler, no search/saved-place/map-pick flow to change origin from GPS or another place).
  - Note: `exitRoutePreview(returnToDetail:)` (`NavigationCoordinator.swift:410-418`) resets `customOrigin = nil`.
- **Regression Risk:** Low–Medium (adding an origin picker must not break `SearchOverlay` single-result selection or `BUG-001` sheet dismissal timing).

### ROUTE-02 — Destination Editing
- **Status:** `PARTIAL`
- **Existing Implementation:**
  - `NavigationCoordinator.swift:67` — `@Published var destination: MapPlaceResult?`.
  - `NavigationMapView.swift:336` — passes `destinationName: nav.destination?.name ?? "Điểm đến"` to `RouteEndpointPanel`.
  - `RoutePreviewComponents.swift:4-51` — renders `destinationName` as static `Text`.
- **Gaps / Technical Debt:**
  - Destination row in `RouteEndpointPanel` is not tappable; users must tap Back, close `PlaceDetailSheet`, search again, and re-enter Route Preview.
- **Regression Risk:** Medium (changing destination in-place should cancel active `routeTask`, clear stale `modeETAs`, update `placeVM.selectedPlace` or detach cleanly, and refit camera).

### ROUTE-03 — Transport Mode Switching
- **Status:** `PARTIAL`
- **Existing Implementation:**
  - `PlaceDetailModels.swift:4-36` — `PlaceTransportMode`: `.automobile` (`"Lái xe"`, `car.fill`), `.walking` (`"Đi bộ"`, `figure.walk`), `.transit` (`"Công cộng"`, `tram.fill`).
  - `NavigationCoordinator.swift:70,115-122` — `@AppStorage("freeband.nav.transportMode")` persists selected mode.
  - `NavigationCoordinator.swift:215-220` — `setTransportMode(_:userLocation:)` cancels prior `routeTask`, clears `routeOptions` & `selectedRouteID`, and calls `calculateRoutes`.
  - `NavigationCoordinator.swift:79,264` — `modeETAs: [PlaceTransportMode: String]` caches the fastest ETA per mode for the current trip.
  - `RoutePreviewComponents.swift:66-123` — `TransportModeSelector` displays segmented buttons with optional cached ETA badge (`modeETAs[mode]`).
- **Gaps / Technical Debt:**
  - Only the currently selected mode has a populated `modeETAs[mode]` until the user manually taps each other mode; unselected tabs show no ETA preview initially (unlike the prototype `.jfif` showing `21 min`, `37 min`, `1 h 29` simultaneously).
  - Cycling mode (visible in `.jfif`) is **unsupported** by Apple `MKDirectionsTransportType`.
  - No `MKTransit` fallback messaging beyond generic `"Không thể tính tuyến đường cho phương tiện này."` (`NavigationCoordinator.swift:271`) when transit is unavailable in Vietnam.
- **Regression Risk:** Low (if pre-fetching ETAs, must throttle/cancel via `Task` so rapid endpoint edits don't spam `MKDirections`).

### ROUTE-04 — Route Options / Preferences (Avoid Tolls / Highways)
- **Status:** `IMPLEMENTED`
- **Existing Implementation:**
  - `NavigationCoordinator.swift:71-76` — `@AppStorage("freeband.nav.avoidTolls")` and `@AppStorage("freeband.nav.avoidHighways")` with `willSet { objectWillChange.send() }`.
  - `NavigationCoordinator.swift:222-230` — `toggleAvoidTolls(userLocation:)` and `toggleAvoidHighways(userLocation:)` immediately recalculate routes.
  - `NavigationCoordinator.swift:536-539` — `makeRequest(...)` applies `request.tollPreference = avoidTolls ? .avoid : .any` and `request.highwayPreference = avoidHighways ? .avoid : .any` when `mode == .automobile`.
  - `RoutePreviewComponents.swift:125-171` — `RoutePreferencesView` renders capsule toggles `"Tránh trạm thu phí"` and `"Tránh cao tốc"` for `.automobile`.
- **Gaps / Technical Debt:** None for core Apple MapKit preferences. (Note: `"Hạn chế đi bộ"` / transit preferences are not exposed, though `MKDirections.Request` has no transit-preference flags anyway.)
- **Regression Risk:** Low.

### ROUTE-05 — Multi-Route Alternatives & Selection
- **Status:** `PARTIAL`
- **Existing Implementation:**
  - `NavigationCoordinator.swift:249` — requests `alternates: true`.
  - `NavigationCoordinator.swift:259-262` — sorts by `expectedTravelTime`, runs geometry-based `deduplicateRoutes` (`NavigationCoordinator.swift:610-632`), stores `routeOptions` (`RouteOption` with stable geometry ID), selects `deduped.first?.id`.
  - `NavigationCoordinator.swift:637-661` — `computeETALabelPlacements(visibleSpan:)` places selected route ETA pill first and searches `[0.5, 0.35, 0.65, 0.25, 0.75]` for non-overlapping alternate pills, hiding colliding alternate pills.
  - `NavigationMapView.swift:70-94` — renders alternate `MapPolyline` (`0x2C5F8A` 55% opacity, width 5), selected `MapPolyline` (`PlaceDetailTheme.brightTeal`, width 7), and tappable `RouteETALabel` annotations.
- **Gaps / Technical Debt:**
  - **No polyline tap selection:** SwiftUI `MapPolyline` has no tap/hit-test handler. If an alternate route's `RouteETALabel` is hidden due to collision, that alternate route is completely unreachable.
  - **No route selection list in sheet:** Users cannot pick among `routeOptions` from inside `RoutePreviewSheet`.
- **Regression Risk:** Medium (custom map tap hit-testing must not interfere with `LongPressGesture` dropped pin or `MapFeature` selection in `.exploring`).

### ROUTE-06 — Route Summary, Steps Preview & Comparison
- **Status:** `MISSING` (only single-route header summary exists)
- **Existing Implementation:**
  - `RoutePreviewComponents.swift:173-223` — `RouteSummaryView` shows selected route duration, `"Đề xuất"` badge if fastest, `"Đến lúc HH:mm • <distance>"`, and `"Qua <route.name>"`.
  - `RoutePreviewSheet.swift:19-67` — `.sheet` has `.presentationDetents([.fraction(0.37), .medium])`, showing `TransportModeSelector`, `RoutePreferencesView`, `RouteSummaryView`, `WatchAlertSettingsCard` (when expanded), and `RouteActionBar`.
- **Gaps / Technical Debt:**
  - **Missing Route Comparison List:** When multiple `routeOptions` exist, there is no list in the `.medium` detent comparing ETA, distance, and `route.name` with tap-to-select.
  - **Missing Turn-by-Turn Steps Preview:** `MKRoute.steps` is never rendered in `RoutePreviewSheet` (even when expanded to `.medium` / `.large`), unlike the prototype `.jfif` middle panel ("Étapes").
- **Regression Risk:** Low (contained inside `RoutePreviewSheet`).

### ROUTE-07 — Swap Origin / Destination
- **Status:** `IMPLEMENTED`
- **Existing Implementation:**
  - `NavigationCoordinator.swift:194-213` — `swapEndpoints(userLocation:)`: swaps `customOrigin` and `destination`; when `customOrigin == nil`, materializes current GPS into a `MapPlaceResult` (`"Vị trí của bạn"`) as the new `destination` and sets `customOrigin` to the old destination, then calls `calculateRoutes`.
  - `RoutePreviewComponents.swift:38-45` — swap button (`arrow.up.arrow.down`) in `RouteEndpointPanel`.
- **Gaps / Technical Debt:**
  - `modeETAs` is not cleared on swap (stale ETAs from the unswapped direction can remain in `TransportModeSelector` for non-active modes until re-selected).
  - Camera does not re-fit after swap completes (`ROUTE-11`).
- **Regression Risk:** Low.

### ROUTE-08 — Departure / Arrival Time Selection
- **Status:** `MISSING / PROVIDER-LIMITED`
- **Existing Implementation:**
  - `NavigationCoordinator.swift:529-541` — `makeRequest(...)` does not set `request.departureDate` or `request.arrivalDate`.
  - No UI exists in `RoutePreviewSheet` or `RouteEndpointPanel` for scheduling departure/arrival time.
- **MapKit Capability Note:** `MKDirections.Request` supports `departureDate` and `arrivalDate` (primarily useful for `.transit` schedules and traffic-aware `.automobile` ETAs where supported). Traffic time-series bar chart (shown in `.jfif` middle panel) is **not** provided by `MKDirections`.
- **Gaps / Technical Debt:**
  - Missing optional Departure/Arrival time picker (`Bây giờ` / `Khởi hành lúc` / `Đến lúc`), though historical traffic bar charts remain unsupported by Apple MapKit.

### ROUTE-09 — Multi-Stop Waypoints
- **Status:** `DEFERRED / CUSTOM IMPLEMENTATION REQUIRED` (Sprint 3.1)
- **Existing Implementation:**
  - `NavigationCoordinator` only models 1 origin (`customOrigin`) and 1 `destination` (`NavigationCoordinator.swift:66-67`).
  - No `waypoints: [MapPlaceResult]` array or multi-leg `MKRoute` stitching exists.
- **MapKit Capability Note:** `MKDirections.Request` only accepts one `source` and one `destination`. Supporting waypoints requires executing N−1 sequential/parallel `MKDirections` requests, stitching polylines, summing distance/ETA, concatenating steps, and tracking active leg index during `updateProgress`.

### ROUTE-10 — Reorder Stops
- **Status:** `DEFERRED / DEPENDS ON ROUTE-09` (Sprint 3.1)
- **Existing Implementation:** None (depends on `ROUTE-09`).

### ROUTE-11 — Map Fit & Route Camera Sync
- **Status:** `PARTIAL`
- **Existing Implementation:**
  - `NavigationMapView.swift:754-778` — `fitCameraToRoutePreview()` computes an `MKMapRect` from `nav.selectedRoute?.polyline.boundingMapRect` adjusted for `topObstructionFraction = 0.19` and `bottomObstructionFraction = 0.40`, with horizontal/vertical padding, and animates `position = .rect(fitted)`.
- **Gaps / Technical Debt:**
  - **Race condition on entry:** `NavigationMapView.swift:415-416` calls `fitCameraToRoutePreview()` synchronously immediately after `nav.enterRoutePreview(...)`, *before* `MKDirections` finishes asynchronously — so `nav.selectedRoute` is `nil` on first entry (or stale) and the camera never fits the newly loaded route!
  - **Missing reactive sync:** No `.onChange` observes `nav.routeOptions.count`, `nav.selectedRouteID`, or `nav.isLoadingRoutes` to fit the camera once routes finish calculating (after entry, `swapEndpoints`, `setTransportMode`, `toggleAvoidTolls`, `toggleAvoidHighways`, or endpoint edits).
  - **Route-switch camera behavior:** Switching `selectedRouteID` does not ensure the newly selected route is framed if it extends outside the viewport.
- **Regression Risk:** Low–Medium (must keep `suppressNextPanExit = true` and not fight user manual pan/zoom after initial fit).

### ROUTE-12 — Save / Share Route
- **Status:** `PARTIAL`
- **Existing Implementation:**
  - **Save:** `NavigationCoordinator.swift:56-63,157-164,437-458,560-571` — `SavedTrip` model persisted in `UserDefaults` (`"freeband.nav.savedTrips"`), toggled via `toggleSaveCurrentTrip()`, wired to `"Lưu"` / `"Đã lưu"` button in `RouteActionBar` (`RoutePreviewComponents.swift:225-261`).
- **Gaps / Technical Debt:**
  - **Share Missing:** No Share button (`ShareLink` / `UIActivityViewController`) in `RoutePreviewSheet` or `RouteActionBar` to export/share route summary + Apple/Google Maps link or coordinates.
  - **Saved Trips UI Missing:** `SavedTrip` is saved to `UserDefaults` and toggled in `RouteActionBar`, but there is no list UI in `SavedPlacesSheet` (or elsewhere) to view/re-open saved trips (verify if needed outside Route Preview).

---

## 3. Route Planning State Management Audit (§16)

- **Single Source of Truth:** `NavigationCoordinator` (`@MainActor final class`, `NavigationCoordinator.swift:62`) owns `mode: NavigationMode`, `customOrigin`, `destination`, `transportMode`, `avoidTolls`, `avoidHighways`, `routeOptions`, `selectedRouteID`, `isLoadingRoutes`, `routeError`, `modeETAs`, and `activeRoute`.
- **Unified Start:**
  - Flow A (`startNavigationFromPreview`, line 281): starts `beginSession(with: selectedRoute)` with **zero recalculation**.
  - Flow B (`startDirectNavigation`, line 290): sets `.calculatingRoute`, requests 1 route, and calls `beginSession(with: route)`.
- **Task Cancellation & Race Protection:**
  - `routeTask?.cancel()` is called at the start of `calculateRoutes`, `startDirectNavigation`, `exitRoutePreview`, and `stopNavigation`.
  - `guard !Task.isCancelled else { return }` prevents stale `MKDirections` responses from overwriting state.
  - **Gap:** `modeETAs` is cleared only in `enterRoutePreview`, NOT in `swapEndpoints` or `exitRoutePreview` or endpoint edits.
- **State Transitions:**
  - `.placeDetail` → `.routePreview` (`enterRoutePreview`) → `.activeNavigation` (`startNavigationFromPreview`)
  - `.placeDetail` → `.calculatingRoute` → `.activeNavigation` (`startDirectNavigation`)
  - `.routePreview` → `.placeDetail` or `.exploring` (`exitRoutePreview(returnToDetail:)`)
  - **Gap:** Interactive `.sheet` swipe-down dismissal (`NavigationMapView.swift:432-439`) sets `nav.exitRoutePreview(returnToDetail: placeVM.selectedPlace != nil)`. If the user edits `destination` in Route Preview without updating `placeVM.selectedPlace`, dismissing back to `.placeDetail` could show the *old* place!

---

## 4. Routing Provider Capabilities Audit (§17)

| Capability | Apple `MKDirections` | Current App Status | Notes |
|---|---|---|---|
| Automobile routing | Supported | Implemented | Supports `tollPreference`, `highwayPreference` |
| Walking routing | Supported | Implemented | `MKDirectionsTransportType.walking` |
| Transit routing | Region-dependent | Implemented | Limited/unavailable in many VN areas |
| Cycling routing | **Not supported** | Not present | `MKDirectionsTransportType` has no `.cycling` |
| Alternate routes | Supported (`requestsAlternateRoutes = true`) | Implemented | Up to ~3 routes; deduplicated by geometry |
| Turn-by-turn steps | Supported (`MKRoute.steps`) | Active nav only | Not yet shown in Route Preview sheet |
| Departure/Arrival date | Supported (`departureDate` / `arrivalDate`) | Missing | Useful mainly for transit/future departure |
| Multi-stop waypoints | **Not supported** in 1 request | Missing | Requires multi-leg orchestration |
| Historical traffic graph | **Not supported** | Missing | `.jfif` shows Google-only traffic histogram |

---

## 5. Performance & iPhone 11 Layout Audit (§18)

- **iPhone 11 (`414 × 896 pt`, top safe `48 pt`, bottom safe `34 pt`):**
  - `RouteEndpointPanel` sits at top (`padding(.top, 8)` inside safe area).
  - `RoutePreviewSheet` uses native `.sheet` with `.presentationDetents([.fraction(0.37), .medium])`, `.presentationBackgroundInteraction(.enabled(upThrough: .fraction(0.37)))`, `.presentationCornerRadius(24)`.
  - `fitCameraToRoutePreview()` reserves `topObstructionFraction = 0.19` and `bottomObstructionFraction = 0.40` — well calibrated for iPhone 11, **once wired to trigger after async route calculation finishes**.
- **Polyline & Label Performance:**
  - `RouteOption.init` samples 9 points once (`RouteOption.samplePoints`) for fast `deduplicateRoutes`.
  - `computeETALabelPlacements` checks 5 candidate fractions against already-placed labels in `O(R * 5)` — very fast.
  - `minimumDistance(from:to:)` strides `max(1, count / 120)` points during GPS updates — bounded `O(120)`.
- **Memory & Lifecycle:**
  - Single persistent `Map` instance in `NavigationMapView` (no recreation across modes).
  - `routeTask` and `rerouteTask` are properly cancelled in `stopNavigation()` and `exitRoutePreview()`.

---

## 6. Regression Protection Checklist (§19)

Before and after Stage B edits, verify no regression in:
1. **Flow A & Flow B parity:** `startNavigationFromPreview` must still use `selectedRoute` directly without recalculation; `startDirectNavigation` must still work from `PlaceDetailSheet` and `SavedPlacesSheet`.
2. **Redmi Watch 5 Active alerts:** `WatchNavigationAlertEngine` + `AppModel.notify` must remain untouched and emoji-free.
3. **Deduplication & ETA pills:** `deduplicateRoutes` (< 60 m avg sep & < 5% distance delta) and `computeETALabelPlacements` (selected route priority) must remain intact.
4. **Native iOS 17 Sheets:** `RoutePreviewSheet` must remain a native `.sheet` (no custom draggable overlay), and `RouteEndpointPanel` / search cover presentation must respect `BUG-001` sheet dismissal timing.
5. **No Valhalla / Motorcycle re-introduction:** Keep purely native MapKit.

---

## 7. Prioritized Stage B Backlog (Missing & Partial Items Only)

> **Rule:** Do not rewrite working features (`ROUTE-04`, `ROUTE-07` core swap, Flow A/B, Watch alerts). Implement only targeted fixes and missing capabilities.

### P0 — High Impact / Core UX Bugs
1. **Fix `ROUTE-11` Camera Fit Sync:**
   - Trigger `fitCameraToRoutePreview()` when `nav.routeOptions` updates (after async `calculateRoutes`, `swapEndpoints`, `setTransportMode`, `toggleAvoidTolls`, `toggleAvoidHighways`, or endpoint edits) while `nav.mode == .routePreview`.
2. **Fix `ROUTE-05` Alternate Route Reachability:**
   - Add a compact route comparison selector inside `RoutePreviewSheet` (or tap-to-select cards) so alternate routes are always selectable even when their map ETA pill is hidden by collision, and optionally add map tap proximity selection (`MapReader.convert` on tap gesture) to select the nearest polyline.
3. **Implement `ROUTE-01` & `ROUTE-02` Endpoint Editing:**
   - Make Origin and Destination rows in `RouteEndpointPanel` tappable to pick a new place (reusing `SearchOverlay` or a lightweight endpoint picker sheet) and update `customOrigin` / `destination`, clear `modeETAs`, and recalculate routes. Sync `placeVM.selectedPlace` if `destination` changes so sheet dismissal returns cleanly.

### P1 — Prototype Parity (`dZe3EgrA...jfif`)
4. **Implement `ROUTE-06` Route Steps Preview & Comparison:**
   - In `RoutePreviewSheet` (`.medium` / `.large` detent), add:
     - Alternate route comparison rows (when `routeOptions.count > 1`).
     - Turn-by-turn **Các chặng đường** (`MKRoute.steps` filtered to non-empty instructions with formatted distance + maneuver icon).
5. **Enhance `ROUTE-03` Transport Mode ETAs:**
   - Optionally pre-fetch lightweight `MKDirections.calculateETA()` for `.automobile`, `.walking`, `.transit` in parallel (cancelled on exit/endpoint change) so all 3 mode chips show live ETAs immediately like the prototype.
6. **Implement `ROUTE-12` Share Journey:**
   - Add a native `ShareLink` button in `RoutePreviewSheet` header (or `RouteActionBar`) sharing origin → destination, ETA, distance, and an Apple/Google Maps URL.

### P2 — Deferred / MapKit-Limited
7. **`ROUTE-08` Departure/Arrival Time:** Optional `DatePicker` (`Khởi hành` / `Đến lúc`) mapped to `MKDirections.Request.departureDate` / `arrivalDate` (note: no traffic histogram).
8. **`ROUTE-09` / `ROUTE-10` Multi-Stop Waypoints:** Out of scope for Apple `MKDirections` single-request architecture unless explicitly approved as a separate multi-leg sprint.

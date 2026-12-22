# Sprint 3.0.3 — Implementation Summary

**Baseline Commit:** `b68fd7d`  

## 1. BLE Recovery & Direct Hold-Channel Dispatch (`BUG-BLE-003`)
- **[BandLink.swift](file:///D:/Project/mi_watch_5_active_navigation/freeband-extended/ios/Freeband/Band/BandLink.swift) & [AppModel.swift](file:///D:/Project/mi_watch_5_active_navigation/freeband-extended/ios/Freeband/App/AppModel.swift):**
  - Added `BLETransportState` (`DISCONNECTED`, `CONNECTING`, `DISCOVERING`, `AUTHENTICATING`, `READY`, `TRANSACTION_ACTIVE`, `RECOVERING`, `FAILED`).
  - Added `BandLink.sendCommands(_:commands:)` (used by `AppModel.notify`): when `purpose == .hold && active && authed && peripheral?.state == .connected && activeTransactionID == nil`, sends encrypted MiAuth frames directly over the live authenticated channel without disconnecting/reconnecting, releasing the transaction ID after `0.45s` flush (with `8.0s` bounded timeout safety recovery).
  - Added transaction ID guards (`activeTransactionID`) across `.hold` and `.send` paths, clearing transaction state cleanly in `release()` and `fail(...)`.
  - Added `forceReconnectHold()` for safe manual recovery.

## 2. Rerouting State Machine & Atomic Replacement (`BUG-NAV-003`)
- **[NavigationCoordinator.swift](file:///D:/Project/mi_watch_5_active_navigation/freeband-extended/ios/Freeband/UI/Navigation/NavigationCoordinator.swift):**
  - Added `ReroutingState` (`NAVIGATING`, `OFF_ROUTE_CONFIRMED`, `REROUTING`, `ROUTE_COMMITTED`, `REACQUIRING_POSITION`).
  - `configureActiveRoute(_:reacquireFrom:)` now resets `offRouteCount = 0` and `offRouteStartTime = nil`, rebuilds `RouteGeometryIndex` + `StepAnchor` array, and matches `lastValidGPSLocation` onto the new route to initialize `distanceAlongActiveRoute`, `displayedUserCoordinate`, and `currentStepIndex`.
  - Added `rerouteEpisodeID`, `emittedOffRouteEpisodes`, `rerouteDirections?.cancel()`, and a `3.5s` `rerouteStabilizeUntil` post-commit stabilization window so `"Đi sai đường"` emits at most once per genuine rerouting episode and obsolete routes cannot trigger another immediate reroute.

## 3. Connection Diagnostics in Settings
- **[ConnectionDiagnosticsView.swift](file:///D:/Project/mi_watch_5_active_navigation/freeband-extended/ios/Freeband/UI/Settings/ConnectionDiagnosticsView.swift)**, **[SettingsView.swift](file:///D:/Project/mi_watch_5_active_navigation/freeband-extended/ios/Freeband/UI/Settings/SettingsView.swift)**, **[Navigation.swift](file:///D:/Project/mi_watch_5_active_navigation/freeband-extended/ios/Freeband/UI/Common/Navigation.swift):**
  - Added **Cài đặt → Kết nối đồng hồ** showing Bluetooth, Stay Connected, Transport state, active BLE transaction + duration, last outcome, last error, last successful dispatch timestamp, plus **Gửi thông báo thử**, **Kết nối lại**, and **Sao chép nhật ký kết nối** (no secrets/keys logged).

## 4. CI Cleanup
- Removed `codemagic.yaml` per user request; retained GitHub Actions `.github/workflows/build-ipa.yml`.

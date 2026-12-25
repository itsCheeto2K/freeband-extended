# Sprint 3.0.5 — GPS Simulator Report

## Architecture
- **Engine:** `RouteSimulatorEngine` in [NavigationRouteSimulator.swift](file:///D:/Project/mi_watch_5_active_navigation/freeband-extended/ios/Freeband/UI/Navigation/NavigationRouteSimulator.swift) interpolates along `RouteGeometryIndex` segments at $10.0\text{ m/s} \times \text{speedMultiplier}$ (`1x`, `2x`, `4x`) with perpendicular lateral offset injection (`±15m` alley noise, `+80m` off-route deviation).
- **Isolation:** When `simulator.isRunning == true`, real `CLLocationManager` updates do not feed `nav.updateProgress`. Stopping navigation or tapping `Dừng Sim` immediately restores real GPS.
- **Reroute Sync:** `.onChange(of: nav.activeRoute)` automatically calls `simulator.syncRoute(newRoute)` so the simulator continues along the newly calculated `MKRoute`.

> **Note:** Simulator tests validate software logic at home, and do **not** replace physical-device acceptance testing.

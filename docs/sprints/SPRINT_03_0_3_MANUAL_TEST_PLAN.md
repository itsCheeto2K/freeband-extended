# Sprint 3.0.3 — Physical Device Acceptance Test Plan

**Devices:** iPhone 11 (iOS 17+) + Xiaomi Redmi Watch 5 Active

1. **Stay Connected + Force-Closed Mi Fitness (`BUG-BLE-003`):**
   - Force-close Mi Fitness, enable **Stay Connected** in Freeband.
   - Open **Cài đặt → Kết nối đồng hồ** and confirm `Transport` reaches `READY`.
   - Send 10 sequential test notifications; verify each dispatches cleanly without getting stuck on `"Đồng hồ đang bận"`.
2. **Restart & Lock Screen Delivery:**
   - Restart Freeband, lock iPhone screen, and confirm BLE reconnects and notifications continue arriving.
3. **Bluetooth Disconnect / Reconnect:**
   - Toggle Bluetooth off/on or walk out of range and back; verify `Kết nối lại` or automatic recovery restores `READY`.
4. **Normal Navigation (≥ 5 Turns) + Arrow Compatibility:**
   - Complete a route with ≥ 5 turns; test `➡️`, `➡`, `→`, and `➜` in **Thông báo điều hướng**.
5. **Intentional Off-Route & Rerouting (`BUG-NAV-003`):**
   - Intentionally deviate from the route; verify **only one** `"Đi sai đường"` alert is emitted per episode, `"🔄 Lộ trình mới"` arrives once, and turn-by-turn alerts resume normally for at least 3 subsequent turns.
   - Trigger a second separate deviation later in the trip and verify a second distinct rerouting episode works cleanly.

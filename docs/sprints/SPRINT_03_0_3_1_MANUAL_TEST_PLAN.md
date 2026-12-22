# Sprint 3.0.3.1 — Final Physical Device Acceptance Checklist

**Devices:** iPhone 11 (iOS 17+) + Xiaomi Redmi Watch 5 Active

1. **Hybrid Candidate Matrix (`Cài đặt → Điều hướng → Thông báo điều hướng`):**
   - Run **Kiểm thử ký tự thay thế (Hybrid Matrix)** for:
     - `Quay đầu trái`: `↶`, `🔙`, `↩️`, `⬅️`
     - `Quay đầu phải`: `↷`, `🔙`, `↪️`, `➡️`
     - `Vào vòng xoay`: `⟳`, `🔄`, `🔃`
     - `Ra lối ra`: `↗`, `🔄`
     - `Bắt đầu điều hướng`: `▶️`, `▶`, `🚦`, `🧭`
   - Record `PASS` / `FAIL` / `PARTIAL` + notes and tap **Sao chép kết quả kiểm thử**.
   - Select the winning glyphs in **Tùy chỉnh từng hướng (Hybrid)**.
2. **BLE Stay Connected & Recovery:**
   - Force-close Mi Fitness, enable **Stay Connected**, send 10 sequential notifications without getting stuck on `"Đồng hồ đang bận"`.
   - Test Bluetooth disconnect and reconnect.
3. **Real-World Navigation & Rerouting:**
   - Complete ≥ 5 normal turns.
   - Trigger 1 genuine reroute episode (`"Đi sai đường"` once), complete 3 subsequent turns, then trigger a 2nd independent rerouting episode.
   - Verify U-turn left/right, roundabout entry/exit, Navigation Started, and Destination Arrival.

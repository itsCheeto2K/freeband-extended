# Sprint 3.0.3.1 — Physical Device Manual Test Plan

**Devices:** iPhone 11 (iOS 17+) + Xiaomi Redmi Watch 5 Active

1. **Unicode Arrow Batch Test (`Cài đặt → Điều hướng → Thông báo điều hướng`):**
   - Confirm default style is **Unicode Arrow**.
   - Run **Kiểm thử Unicode Arrow** across all 11 items (`↑`, `←`, `→`, `↖`, `↗`, `↶`, `↷`, `⟳`, `↗` exit, `▶`, `◎`).
   - Record `PASS` / `FAIL` / `PARTIAL` for each glyph and tap **Sao chép kết quả kiểm thử**.
2. **BLE Hold-Channel Stress Test (`Cài đặt → Kết nối đồng hồ`):**
   - Force-close Mi Fitness, enable **Stay Connected**, confirm `Transport == READY`.
   - Send 10+ sequential notifications and verify `writeQueue` drains cleanly without getting stuck on `"Đồng hồ đang bận"`.
3. **Rerouting & Real-World Navigation:**
   - Navigate a route with ≥ 5 turns, intentionally deviate once to trigger reroute (`"Đi sai đường"` once, `"🔄 Lộ trình mới"` once), confirm normal turns resume, then trigger a second independent deviation.

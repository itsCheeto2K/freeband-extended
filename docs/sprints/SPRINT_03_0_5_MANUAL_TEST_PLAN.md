# Sprint 3.0.5 — Manual Test Plan (iPhone 11 + Redmi Watch 5 Active)

1. **Settings UI & Contrast:**
   - Open **Band → Freeband settings → Navigation**: verify **Navigation Alerts** and **Watch Connection** are in English.
   - Open **Watch Connection**: verify **Send Test Notification** button is clearly readable (blue background, white text — no white-on-white).
   - Open **Navigation Alerts**: verify removed compatibility test/global style UI is gone, per-maneuver symbols remain intact, and changes persist after restart.
2. **At-Home GPS Simulator Verification:**
   - Start any route and tap **Giả lập (Test tại nhà)**.
   - Test `1x`/`2x`/`4x`, verify Redmi Watch 5 Active receives Vietnamese 3-line alerts at expected distances.
   - Tap **Nhiễu 15m** and verify Blue Dot stays on the main road.
   - Tap **Lệch 80m** and verify `"Đi sai đường"` → reroute → `"🔄 Lộ trình mới"` → simulator resumes on the new route.
3. **Physical Road Acceptance:**
   - Real-world drive/ride remains mandatory before freezing Sprint 3.

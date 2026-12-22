# Sprint 3.0.2 — Manual Test Plan (iPhone 11 + Redmi Watch 5 Active)

## Part A — Arrow Compatibility Testing (`Cài đặt → Điều hướng → Thông báo điều hướng`)
1. Open **Band → Freeband settings → Điều hướng → Thông báo điều hướng**.
2. Verify **Kiểu mũi tên** (`Emoji Arrow`, `Unicode Arrow`, `Decorative Arrow`, `Text Only`) persists across app restart.
3. Verify live 3-line preview updates immediately on style/maneuver change.
4. Run **Mode A** (individual test) and **Mode B**:
   - `Kiểm thử Emoji Arrow`
   - `Kiểm thử Unicode Arrow`
   - `Kiểm thử Decorative Arrow`
   - `So sánh mũi tên phải (➡️ / ➡ / → / ➜)`
5. Inspect each notification on Redmi Watch 5 Active and mark `PASS` / `FAIL` / `PARTIAL` with notes.
6. Tap **"Sao chép kết quả kiểm thử"** and share the exported Markdown report.

## Part B — Real-World Navigation Regression
1. Straight road with nearby alleys (confirm Blue Dot stays on main road).
2. Route with ≥ 5 turns & 2 consecutive same-direction turns (confirm all turns alert in 3-line format using selected arrow style).
3. Closely spaced turns (10–25 m) and intentional off-route rerouting.
4. Screen locked & backgrounded navigation.
5. Verify test notifications are disabled during active navigation.

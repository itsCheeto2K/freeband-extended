# Sprint 3 — Manual Test Plan (iPhone 11 + Redmi Watch 5 Active)

**Target Device:** iPhone 11 (`414 × 896 pt` @2x, iOS 17+)  
**Companion Watch:** Xiaomi Redmi Watch 5 Active

## Checklist

1. **Camera Sync (`ROUTE-11`):**
   - [ ] Enter Route Preview from Place Detail; verify route fits cleanly between `RouteEndpointPanel` and collapsed `.fraction(0.37)` `RoutePreviewSheet` after async calculation finishes.
   - [ ] Toggle `Tránh trạm thu phí` / `Tránh cao tốc`, switch transport mode, and tap Swap; verify camera refits without jumping during sheet drag or GPS updates.
   - [ ] Pan/zoom manually after fit; verify camera stays where user panned.
2. **Origin & Destination Editing (`ROUTE-01`, `ROUTE-02`, `ROUTE-07`):**
   - [ ] Tap Origin row → pick a searched place / saved place / coordinate / Plus Code; verify route & ETA chips update and old ETAs clear.
   - [ ] Tap Origin row → tap `"Vị trí của bạn"` to restore live GPS origin.
   - [ ] Tap Destination row → pick a new place; swipe down to dismiss Route Preview and verify `PlaceDetailSheet` shows the updated destination (not the old place).
   - [ ] Tap Swap (`arrow.up.arrow.down`); verify endpoints swap, `modeETAs` refreshes, and camera refits.
3. **Alternative Routes & Steps (`ROUTE-05`, `ROUTE-06`):**
   - [ ] On a trip with 2+ routes, verify tapping an alternate ETA pill OR tapping near the alternate polyline on the map selects it.
   - [ ] Drag sheet to `.medium` / `.large`; verify `RouteAlternativesList` highlights the active route and `RouteStepsList` scrolls smoothly with real `MKRoute.steps` instructions.
4. **Transport Modes & Time Option (`ROUTE-03`, `ROUTE-08`):**
   - [ ] Verify inactive mode chips show prefetched ETAs (or `–` when transit is unavailable in the area) without blocking the active route.
   - [ ] Expand sheet and test `Bây giờ`, `Khởi hành lúc`, and `Đến lúc` (`DatePicker`); verify routes recalculate.
5. **Share Journey (`ROUTE-12`):**
   - [ ] Tap Share (`square.and.arrow.up`); verify iOS Share Sheet shares origin, destination, ETA, distance, Apple Maps URL, and disclaimer.
6. **Navigation Handoff & Smartwatch Regression (§12, §13):**
   - [ ] With GPS origin (`customOrigin == nil`), select an alternate route and tap `Bắt đầu`; verify Active Navigation uses the exact selected route geometry/steps without recalculating.
   - [ ] With a custom origin > 300 m away from GPS, tap `Bắt đầu`; verify the mismatch alert appears (`Dẫn từ vị trí hiện tại` vs `Giữ tuyến đã chọn` vs `Hủy`).
   - [ ] Verify Redmi Watch 5 Active receives turn alerts ONLY during Active Navigation (never during Route Preview or alternate selection).

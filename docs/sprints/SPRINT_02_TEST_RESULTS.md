# Sprint 2 — Stage C: Test Results & Validation

> **Baseline commit:** `a191b49` (+ concurrency fix `searchGeneration` trong `MapSearchModel.swift`)
> **Môi trường:** Windows (Python 3 automated logic tests). Không có Xcode / Simulator / Instruments / iPhone thật tại chỗ.
> **Trạng thái Freeze:** **CHƯA FREEZE** (cần hoàn tất manual testing trên iPhone 11 thật trước khi freeze).

---

## 1. Tổng hợp kết quả

| Loại test | Total | PASS | FAIL | BLOCKED | NOT RUN |
|---|---:|---:|---:|---:|---:|
| Manual test iPhone 11 (đợt 1) | **41** | **36** | **5** (`TC-25`, `TC-31`, `TC-37`, `TC-38`, `TC-39`) | 0 | 0 |
| Automated unit tests (thuật toán thuần — đã bao gồm `BUG-021/022/023`) | **45** | **45** | 0 | 0 | 0 |
| Concurrency audit (phát hiện & đã vá lỗi `searchGeneration`) | **1** | **1** *(đã vá)* | 0 | 0 | 0 |
| Retest `TC-25`, `TC-31`, `TC-37` trên iPhone 11 | **3** | 0 | 0 | 0 | **PENDING** |
| `TC-38`, `TC-39` (Share Extension target) | **2** | 0 | 0 | **2** *(Phương án A chưa tạo `.appex`)* | 0 |

Chi tiết nguyên nhân gốc & cách sửa: xem `docs/sprints/SPRINT_02_BUGFIX_REPORT.md`.

---

## 2. Lỗi thực tế phát hiện trong Stage C & đã sửa tối thiểu

- **Concurrency Bug (`MapSearchModel.swift`):**
  - **Root cause:** `runCategorySearch` và `execute` gọi `activeSearch?.cancel()`, nhưng nếu callback của Query A đã được đẩy vào main queue trước khi `cancel()` chạy, closure vẫn cập nhật `results`, `isSearching`, `errorMessage` — **ghi đè kết quả Query B mới hơn**, hoặc vô tình kích hoạt retry mở rộng bán kính (`initialRadius: maxRadius`) cho Query A đã hủy.
  - **Fix tối thiểu:** Thêm `private var searchGeneration: UInt64 = 0`, tăng tại `clearSearch()`, `runCategorySearch(...)`, `execute(...)`, và kiểm tra `guard let self, self.searchGeneration == generation else { return }` ngay đầu mỗi callback.

---

## 3. Kết quả 18 Unit Tests đã chạy thực tế (`PASS: 18/18`)

- **CoordinateParser (8/8 PASS):**
  - `10.7769, 106.7009` → `(10.7769, 106.7009)`
  - `10.7769 106.7009` → `(10.7769, 106.7009)`
  - `10.7769° N, 106.7009° E` → `(10.7769, 106.7009)`
  - `10.5° S, 105.5° W` → `(-10.5, -105.5)`
  - Reject `91.0, 106.7`, `10.7, 181.0`, `NaN, 106.7`, `UEH Co so B`
- **shortestAngleDelta (4/4 PASS):**
  - `350° → 10° = +20°`, `10° → 350° = -20°`, `359° → 1° = +2°`, `1° → 359° = -2°`
- **Valhalla polyline6 round-trip (1/1 PASS):**
  - Encode/decode độ chính xác `< 1e-6` trên tọa độ TP.HCM & Đồng Tháp.
- **Plus Code regex extraction (5/5 PASS):**
  - `GRCF+MJV, QLN2, Tháp Mười, Đồng Tháp, Việt Nam` → `GRCF+MJV`
  - `GR9H+G7, Tháp Mười, Đồng Tháp, Việt Nam` → `GR9H+G7`
  - `7P27GRCF+MJV` → `7P27GRCF+MJV`
  - Reject `GRCF+M` (1 ký tự sau `+`), reject `AAAA+11` (ký tự ngoài alphabet)

---

## 4. Build Result
- Commit `a191b49` đã build thành công unsigned Release `.ipa` trên GitHub Actions (`Freeband-IPA.zip` — `2,932,592 bytes`).
- Bản vá `searchGeneration` sẽ được GitHub Actions build lại sau khi người dùng duyệt push.

---

## 5. Checklist cần kiểm thử trên iPhone 11 thật trước khi Freeze Sprint 2
- [ ] **Voice Search (`SEARCH-03`):** cấp quyền Mic/Speech → nói tiếng Việt → kiểm tra transcript vào Search Bar → đóng Search View kiểm tra micro tắt ngay.
- [ ] **Autocomplete (`SEARCH-02`):** gõ nhanh liên tục không lag bàn phím, không duplicate, không kết quả cũ ghi đè.
- [ ] **Nearby / Category (`SEARCH-05`, `SEARCH-07`):** nhấn `Nhà hàng`, `Tiện lợi`, `Siêu thị`, `Nhà thuốc`, `ATM` → đúng khu vực, không teleport sang `"Hang"`.
- [ ] **Search This Area (`SEARCH-06`):** kéo bản đồ sau cả category search lẫn text search → hiện nút `"Tìm kiếm khu vực này"`.
- [ ] **Long Press Dropped Pin (`SEARCH-08`):** nhấn giữ `0.55 s` không xung đột pan/zoom → mở `PlaceDetailSheet` → copy tọa độ & Full Plus Code.
- [ ] **Plus Code (`SEARCH-10`):** kiểm tra cả 3 dạng `GRCF+MJV...` và `GR9H+G7...` trả về đúng vị trí trên bản đồ.
- [ ] **Coordinate Search (`SEARCH-11`):** nhập `10.7769, 106.7009` và `10.7769° N, 106.7009° E`.
- [ ] **Regression:** GPS Blue Dot, Heading Cone, POI Sheet native detents, Route Preview, `BUG-001` (Search không đè POI Sheet), thông báo 3 dòng Redmi Watch 5 Active.

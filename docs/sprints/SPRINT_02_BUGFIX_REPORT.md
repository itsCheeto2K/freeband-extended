# Sprint 2 — Stage C Bugfix Report (`BUG-021` → `BUG-024`)

> **Baseline manual test trên iPhone 11:** 36/41 PASS (87.80%), 5 FAIL (`TC-25`, `TC-31`, `TC-37`, `TC-38`, `TC-39`).
> **Trạng thái Freeze:** **CHƯA FREEZE** (chờ người dùng retest bản build mới trên iPhone 11).

---

## 1. `BUG-021` (`TC-25`, P0) — Incorrect Category Search Intent

- **Root cause:** Khi gõ `"Nhà hàng"`, `"Quán ăn"`, `"Nha hang"`, `"Quan an"` vào Search Bar, `SearchInputRouter.classify(_:)` phân loại thành `.textQuery(...)` và gửi vào `MKLocalSearch` (`naturalLanguageQuery`, `selectFirst: true`), khiến Apple geocoder khớp chuỗi con `"Hang"`/`"Quan"` và teleport camera sang địa điểm không liên quan.
- **Files đã sửa:**
  - `ios/Freeband/UI/Navigation/Search/SearchInputRouter.swift`: thêm **`matchExactCategory(_:)`** dựa trên bảng alias **khớp chính xác** (bỏ dấu tiếng Việt, chuyển `đ → d`, cắt hậu tố `" gan day"`). Tên địa điểm riêng như `"Nhà hàng Hoa Sứ"`, `"Quán ăn Ba Miền"`, `"Highlands Coffee Nguyễn Tri Phương"` **không** khớp và vẫn giữ là `.textQuery`.
  - `ios/Freeband/UI/Navigation/SearchOverlay.swift` & `NavigationMapView.swift`: thêm callback `onSelectCategory`, gọi thẳng `searchModel.toggleCategory(...)` (`MKLocalPointsOfInterestRequest` + `MKPointOfInterestFilter`, **không** tự chọn first result, **không** mở `PlaceDetailSheet`, **không** teleport camera).
- **Automated tests:** **12/12 PASS**.

---

## 2. `BUG-022` (`TC-37`, P0) — Invalid Coordinate Validation & Stale Result

- **Root cause:** `CoordinateParser.asCustomPlace` trả `nil` cho cả input không phải tọa độ lẫn tọa độ sai miền (`91, 106.7009`), khiến `SearchInputRouter` **fallback sang `.textQuery("91, 106.7009")`** và hiển thị lại kết quả cũ / không báo lỗi rõ ràng.
- **Files đã sửa:**
  - `ios/Freeband/UI/Navigation/Search/CoordinateParser.swift`: tách 3 trạng thái `CoordinateParseResult` (`.notCoordinate`, `.valid`, `.invalid(String)`). Chặn `lat ∉ [-90, 90]`, `lon ∉ [-180, 180]`, `NaN`, `Infinity`, không đảo lat/lon.
  - `ios/Freeband/UI/Navigation/Search/SearchInputRouter.swift`: thêm `case invalidCoordinate(String)`.
  - `ios/Freeband/UI/Navigation/SearchOverlay.swift`: khi gặp `.invalidCoordinate`, gọi **`searchModel.clearSearch()`** (hủy request đang chạy, tăng `searchGeneration`, xóa kết quả cũ), hiện lỗi rõ ràng *"Tọa độ không hợp lệ. Vĩ độ phải từ -90 đến 90. Kinh độ phải từ -180 đến 180."*, không tạo POI, không focus camera.
- **Automated tests:** **11/11 PASS**.

---

## 3. `BUG-023` (`TC-31`, P1) — Google Maps Directions URL Import

- **Root cause:** Test thực tế URL `https://maps.app.goo.gl/dQrAQuJzBQjARJn27` redirect HTTP 302 tới:
  `https://www.google.com/maps/dir/.../@10.6968294,105.5908375,9z/data=!3m1!4b1!4m14!4m13!1m5!1m1!1s...!2m2!1d106.6762965!2d10.8015925!1m5!1m1!1s...!2m2!1d105.8281683!2d10.5188789!3e0...`
  `parseDirectionsURL` cũ chỉ đọc `origin=`/`destination=` hoặc cặp tọa độ thô trong path, **chưa đọc `!1d<lon>!2d<lat>` và `!3e<mode>` trong `data=`**, nên `origin.coordinate` và `destination.coordinate` đều `nil`.
- **File đã sửa:** `ios/Freeband/UI/Navigation/ExternalImport/GoogleMapsURLResolver.swift`
  - Thêm `extractDataWaypointCoordinates(from:)` đọc **`!1d<longitude>!2d<latitude>`** (lưu ý: `lon` đứng trước `lat`!).
  - Thêm `extractDataTravelMode(from:)` đọc **`!3e0` (driving), `!3e1` (bicycling), `!3e2` (walking), `!3e3` (transit)**.
  - Thêm `resolveEndpoint(_:near:)` fallback theo **Plus Code trước**, sau đó `MKLocalSearch` nếu URL không chứa `!1d!2d`.
- **Automated tests (trên URL thật):** **4/4 PASS**:
  - Origin: `(10.8015925, 106.6762965)` (Phú Nhuận, TP.HCM)
  - Destination: `(10.5188789, 105.8281683)` (Tháp Mười, Đồng Tháp)
  - Travel mode: `!3e0` (`driving`)

---

## 4. `BUG-024` (`TC-38`, `TC-39`, P1) — Google Maps Share Extension

- **Stage A Audit — Sự thật hiện tại:**
  - `ios/project.yml` **chưa có** target `FreebandShareExtension`, **chưa có** `.appex` trong app bundle, và **chưa có** App Group entitlements (`com.apple.security.application-groups`).
  - Lý do: trong Sprint 1.6 người dùng đã chủ động chọn **Phương án A** (chỉ bật Manual Paste Import + `ExternalImportQueue` để giữ unsigned `.ipa` không entitlements tương thích tối đa với SideStore/AltStore).
- **Trạng thái:** **`TC-38` và `TC-39` là giới hạn có chủ đích của Phương án A (`NOT IMPLEMENTED YET`)**, không phải bug hồi quy. Khi cần xuất hiện trực tiếp trong Google Maps Share Sheet, cần chuyển sang **Phương án B** (thêm target `FreebandShareExtension` + App Group `group.dev.cobanov.freeband` + xác minh resign trên SideStore/AltStore).
- **Fallback đang hoạt động:** `ExternalImportQueue` (atomic JSON + cold/warm launch consumer) + nút **Dán liên kết Google Maps**.

---

## 5. Tổng kết Automated Tests mới
- **27/27 PASS** (`BUG-021`: 12/12, `BUG-022`: 11/11, `BUG-023`: 4/4).
- **Regression trước đó:** 18/18 PASS (tổng **45/45** test tự động thuật toán thuần PASS).
- **Physical device retest:** Chờ build IPA mới và retest `TC-25`, `TC-31`, `TC-37` trên iPhone 11 thật.

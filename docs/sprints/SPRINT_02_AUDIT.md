# Sprint 2 — Complete Search Engine (`Stage A Audit`)

> **Phạm vi:** Chỉ audit source code tĩnh (Stage A). **Chưa chỉnh sửa mã nguồn ứng dụng.**
> **Baseline commit:** `dabae9e` (`Implement Sprint 1.7 RoutingProvider abstraction and Valhalla motorcycle routing`)
> **Target device:** iPhone 11 (`414 × 896 pt`, iOS 17+)
> **Môi trường:** Windows (không có Xcode / Simulator / iPhone thật để chạy test runtime).

---

## 1. Executive Summary

- **Tổng số tính năng chính:** **8** (`SEARCH-01` → `SEARCH-08`)
- **Tổng số regression / integration features:** **4** (`SEARCH-09` → `SEARCH-12`)
- **Tổng cộng:** **12**
- **IMPLEMENTED:** **4** (`SEARCH-01`, `SEARCH-07`, `SEARCH-09`, `SEARCH-10`)
- **PARTIAL:** **5** (`SEARCH-02`, `SEARCH-04`, `SEARCH-05`, `SEARCH-06`, `SEARCH-12`)
- **MISSING:** **3** (`SEARCH-03` Voice Search, `SEARCH-08` Long Press Dropped Pin, `SEARCH-11` Direct Coordinate Search)
- **UNSUPPORTED:** **0**
- **UNKNOWN:** **0**
- **Verification coverage:** `STATIC_ONLY` (12/12 — chưa có unit/UI test cho Search Engine trong `ios/tests/`).

### Critical Blockers & Gaps chính
1. **`SEARCH-03` (MISSING):** Nút mic trong `SearchOverlay` hiện chỉ hiện text gợi ý nhấn micro trên bàn phím; chưa tích hợp Apple `Speech` framework và `ios/project.yml` chưa có `NSMicrophoneUsageDescription` / `NSSpeechRecognitionUsageDescription`.
2. **`SEARCH-08` (MISSING):** Chưa có thao tác nhấn giữ (long press) trên bản đồ để thả dropped pin, reverse geocode, và sao chép tọa độ / Full Plus Code.
3. **`SEARCH-11` (MISSING):** Chưa có `CoordinateSearchParser` nhận trực tiếp decimal degrees (`10.7769, 106.7009`, `10.7769 106.7009`, `10.7769° N, 106.7009° E`) trong `UnifiedSearchInputRouter`.
4. **`SEARCH-02` (PARTIAL):** `MKLocalSearchCompleter` chưa có debounce (`250–350 ms`) — cập nhật `queryFragment` ngay trên mỗi ký tự gõ.
5. **`SEARCH-04` (PARTIAL):** `maxHistory = 15` (spec đề xuất `50`), chưa lưu tọa độ trên `SearchHistoryEntry`.
6. **`SEARCH-05` (PARTIAL):** `MapQuickCategory` hiện có **7** danh mục; thiếu `Cửa hàng tiện lợi`, `Siêu thị`, `Nhà thuốc`, `ATM`.

---

## 2. Feature Audit Matrix (12 features)

| ID | Feature | Impl | Verify | Source Path & Symbols | Existing behavior | Missing / Known issues | Regression risk | Recommended action |
|---|---|---|---|---|---|---|---|---|
| `SEARCH-01` | Place & Address Search | IMPLEMENTED | STATIC_ONLY | `MapSearchModel.swift` (`search(query:)`, `runLocalSearch`) | `MKLocalSearch` với region bias (không khóa cứng toàn quốc), hỗ trợ tiếng Việt có/không dấu. | Đang tự chọn `selectedPlace = mapped.first` khi submit query — nên xác nhận trước khi bay camera nếu nhiều kết quả. | Low | Giữ nguyên core; thêm guard không tự teleport khi kết quả mơ hồ. |
| `SEARCH-02` | Autocomplete & Suggestions | PARTIAL | STATIC_ONLY | `MapSearchModel.swift:239,276-283` (`MKLocalSearchCompleter`), `SearchOverlay.swift` | Gợi ý real-time tên + địa chỉ phụ, không reverse geocode từng dòng, không di chuyển camera khi đang nhập. | **Chưa debounce** (gọi thẳng `completer.queryFragment` mỗi ký tự), chưa deduplicate title+subtitle, `ForEach` dùng `\.offset` thay vì stable ID. | Medium | Thêm debounce `280 ms` + deduplicate + stable ID. |
| `SEARCH-03` | Voice Search | MISSING | STATIC_ONLY | `SearchOverlay.swift`, `ios/project.yml` | Nút `mic.fill` chỉ hiện hint *"Nhấn biểu tượng micro trên bàn phím"*. | Chưa có `Speech` framework (`SFSpeechRecognizer` `vi-VN`), `AVAudioEngine`, listening/stop/cancel UI, và thiếu `NSMicrophoneUsageDescription` + `NSSpeechRecognitionUsageDescription` trong `project.yml`. | Low | Triển khai `VoiceSearchController` (on-device khi hỗ trợ, tự dừng khi đóng `SearchOverlay`). |
| `SEARCH-04` | Search History | PARTIAL | STATIC_ONLY | `MapSearchModel.swift:267,618-619` (`SearchHistoryEntry`) | Persist bằng `UserDefaults`, đưa mục dùng gần nhất lên đầu, dedup theo query, xóa từng mục / xóa hết. | `maxHistory = 15` (cần tăng lên `50`); chưa lưu tọa độ/placeName/searchType trên `SearchHistoryEntry`. | Low | Tăng `maxHistory = 50` và bổ sung optional `latitude`/`longitude`/`searchType`. |
| `SEARCH-05` | Nearby Search | PARTIAL | STATIC_ONLY | `MapSearchModel.swift:39-84` (`MapQuickCategory`), `QuickCategoryBar.swift` | `MKLocalPointsOfInterestRequest` + `MKPointOfInterestFilter`, bán kính 2 km (mở rộng 5 km), sort theo khoảng cách GPS thật. | Có 7 danh mục; thiếu `Cửa hàng tiện lợi`, `Siêu thị`, `Nhà thuốc`, `ATM`. Chưa hiện khoảng cách trong list kết quả phụ. | Low | Bổ sung các danh mục MapKit hỗ trợ thật. |
| `SEARCH-06` | Search This Area | PARTIAL | STATIC_ONLY | `MapSearchModel.swift` (`showSearchThisArea`, `searchCategoryInCurrentArea`), `NavigationMapView.swift` | Nút `"Tìm kiếm khu vực này"` hiện khi đã chọn **category** và kéo bản đồ `> 350 m`. | Chưa hỗ trợ "Tìm trong khu vực này" cho **text search** (hiện chỉ bật khi `selectedCategory != nil`); chưa tách hoàn toàn programmatic camera move khi focus POI. | Low | Mở rộng cho cả text query + guard programmatic camera move. |
| `SEARCH-07` | Category Search | IMPLEMENTED | STATIC_ONLY | `MapSearchModel.swift` (`toggleCategory`, `runCategorySearch`) | Dùng `MKLocalPointsOfInterestRequest` + `MKPointOfInterestFilter`, lọc trong bán kính, sắp xếp theo khoảng cách, **không** tự chọn item đầu hay teleport camera (đã fix lỗi `"Nhà hàng" → "Hang"`). | Không có. | Low | Giữ nguyên; bổ sung unit test chống regression. |
| `SEARCH-08` | Long Press & Dropped Pin | MISSING | STATIC_ONLY | `NavigationMapView.swift` | Chưa có thao tác nhấn giữ thả pin. | Cần `MapReader` (`proxy.convert(point, from: .local)`) + `LongPressGesture`, reverse geocode `CLGeocoder`, mở `PlaceDetailSheet` với tọa độ gốc người dùng chọn + copy tọa độ / Full Plus Code. | Medium | Triển khai `MapReader` + long press không xung đột pan/zoom/rotate. |
| `SEARCH-09` | Google Maps URL Regression | IMPLEMENTED | STATIC_ONLY | `ExternalImport/GoogleMapsURLResolver.swift` | Hỗ trợ short/full/place/directions/pin URL, max 5 redirects, 8s timeout, tách `!3d!4d` với `@camera`. | Chưa có unit test tự động. | Low | Giữ nguyên; bổ sung test vector. |
| `SEARCH-10` | Plus Code Regression | IMPLEMENTED | STATIC_ONLY | `ExternalImport/OpenLocationCode.swift`, `GoogleMapsURLResolver.swift`, `SearchOverlay.swift` | Đã có `isValid`, `isShort`, `isFull`, `recoverNearest`, `decode`, `extractComponents`, ưu tiên trước normal address search. | Chưa có hàm copy Full Plus Code trong `PlaceDetailSheet` (phục vụ `SEARCH-08`). | Low | Giữ nguyên; thêm encoder public để copy Full Plus Code. |
| `SEARCH-11` | Coordinate Search | MISSING | STATIC_ONLY | Chưa có `CoordinateParser` riêng trong search router | Chỉ parse tọa độ nằm trong Google Maps URL (`q=`/`query=`/`ll=`), **chưa** parse tọa độ gõ thẳng vào Search Bar (`10.7769, 106.7009`, `10.7769 106.7009`, `10.7769° N, 106.7009° E`). | Thiếu validator `lat ∈ [-90, 90]`, `lon ∈ [-180, 180]`, chặn `NaN`/`Infinity`. | Low | Tạo `CoordinateParser` và đưa vào `SearchInputRouter` trước normal search. |
| `SEARCH-12` | Share Extension Regression | PARTIAL | STATIC_ONLY | `ExternalImportQueue.swift` | Có atomic JSON queue + dedup + cold/warm launch consumer (`onAppear` + `scenePhase == .active`) và nút **Dán liên kết Google Maps** hoạt động đầy đủ. | Chưa bật target `FreebandShareExtension` + App Group entitlements (đã chủ động chọn Phương án A cho bản unsigned SideStore/AltStore IPA). | Low | Giữ manual paste fallback; nâng cấp extension target khi có signing hỗ trợ App Group. |

---

## 3. Current Architecture & Unified Search Router

Hiện luồng xử lý input đang nằm rải rác giữa `SearchOverlay.submitQuery()`, `SearchOverlay.pasteAndImportGoogleMapsLink()`, và `MapSearchModel`:

```
SearchOverlay.submitQuery()
  ├── OpenLocationCode.extractComponents()  (Plus Code)
  └── MapSearchModel.search(query:)         (Normal MKLocalSearch)

SearchOverlay.pasteAndImportGoogleMapsLink()
  └── GoogleMapsURLResolver.resolve()       (Plus Code → URL → MKLocalSearch)
```

**Đề xuất chuẩn hóa ở Stage B (`SearchInputRouter`):** một entry point duy nhất theo đúng thứ tự:
1. **Google Maps URL** (`GoogleMapsURLResolver`)
2. **Plus Code** (`OpenLocationCode`)
3. **GPS Coordinates** (`CoordinateParser` — decimal degrees, độ/hướng N/S/E/W)
4. **Normal Place / Address** (`MapSearchModel` / `MKLocalSearch`)

Cả **Search Bar**, **Voice Search transcript**, **Clipboard Paste**, và **Share Extension** (sau này) đều đi qua cùng `SearchInputRouter`.

---

## 4. Proposed Stage B Backlog

| Priority | Task ID | Feature | Description | Complexity |
|---|---|---|---|---|
| **P0** | `S2-01` | `SEARCH-11`, §16 | Tạo `CoordinateParser` + `SearchInputRouter` (URL → Plus Code → Coordinates → Normal Search). | **S** |
| **P0** | `S2-02` | `SEARCH-02` | Thêm debounce `280 ms`, deduplication, và stable ID cho `MKLocalSearchCompleter`. | **S** |
| **P0** | `S2-03` | `SEARCH-08`, `SEARCH-10` | Thêm Long Press Dropped Pin qua `MapReader` + `CLGeocoder` reverse geocode + nút sao chép Full Plus Code trong `PlaceDetailSheet`. | **M** |
| **P1** | `S2-04` | `SEARCH-04` | Tăng `maxHistory = 50`, thêm tọa độ & searchType cho `SearchHistoryEntry`. | **S** |
| **P1** | `S2-05` | `SEARCH-05`, `SEARCH-06` | Bổ sung category (`Cửa hàng tiện lợi`, `Siêu thị`, `Nhà thuốc`, `ATM`) và mở rộng `Tìm trong khu vực này` cho text search. | **S** |
| **P1** | `S2-06` | `SEARCH-03` | Triển khai `VoiceSearchController` (`Speech` framework `vi-VN`, ưu tiên on-device, stop/cancel, permissions trong `project.yml`). | **M** |
| **P2** | `S2-07` | §19 | Thêm Swift test harness cho `SearchInputRouter`, `CoordinateParser`, `OpenLocationCode`, history dedup. | **M** |

---

## 5. Completion Gate
- **Đã xuất:** `docs/sprints/SPRINT_02_AUDIT.md`.
- **Chưa chỉnh sửa bất kỳ source code nào** (đúng quy tắc Stage A).
- **Môi trường:** Windows (chưa có Xcode / iPhone thật để test voice recognition hay runtime UI).

Chờ bạn phê duyệt để chuyển sang **Sprint 2 — Stage B** (làm trọn bộ `S2-01` → `S2-06` hay chọn từng mục trước).

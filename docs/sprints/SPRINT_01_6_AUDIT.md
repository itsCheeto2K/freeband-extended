# Sprint 1.6 — Google Maps Share Extension & External Location Import (`Audit`)

> **Trạng thái:** Audit hoàn tất — **chưa chỉnh sửa source code**, chờ người dùng phê duyệt trước khi triển khai.
> **Baseline commit:** `c84ba26` (`Add Sprint 1.5 Redmi Watch 5 Active turn alert engine`)
> **Target device:** iPhone 11 (`414 × 896 pt`, iOS 17+)

---

## 1. Existing Codebase Audit

| Hạng mục | Hiện trạng | Ghi chú |
|---|---|---|
| Xcode project generator | `ios/project.yml` (XcodeGen) | Chỉ có **1 target** `Freeband` (`type: application`). |
| Bundle ID | `dev.cobanov.freeband` | Khai báo trong `ios/project.yml:48`. |
| Entitlements & App Groups | **Chưa có** | `ios/tools/build-ipa.sh:4` ghi rõ: *"Freeband has no entitlements of its own."* |
| URL Schemes (`CFBundleURLTypes`) | **Chưa có** | `project.yml` chưa khai báo custom scheme. |
| Deep link handler (`.onOpenURL`) | **Chưa có** | `FreebandApp.swift` chỉ xử lý `scenePhase`, `link.bluetooth`, `onboarded`. |
| Share Extension target | **Chưa có** | Cần thêm target `FreebandShareExtension` trong `ios/project.yml` nếu muốn xuất hiện trong iOS Share Sheet. |
| POI Selection Pipeline | **Đã có** | `NavigationMapView.openPlaceDetail(_ place: MapPlaceResult)` nhận thẳng `MapPlaceResult(stored: StoredPlace)` — **hỗ trợ sẵn Custom POI** không cần tồn tại trong Apple Maps database! |
| Route Preview Pipeline | **Đã có** | `NavigationCoordinator.enterRoutePreview(destination:userLocation:)` + `RoutePreviewSheet` + `RouteEndpointPanel`. Chưa có overload nhận sẵn `customOrigin` khi import directions. |
| Active Navigation & Watch Alerts | **Đã có** | `NavigationCoordinator` + `WatchNavigationAlertEngine` (3 dòng tiếng Việt thuần, không emoji/mũi tên Unicode, Redmi Watch 5 Active). |

---

## 2. Giới hạn kỹ thuật & Rủi ro quan trọng

### 2.1. Sideloading (SideStore / AltStore) & App Groups
- Repo đang build **unsigned Release `.ipa`** qua `ios/tools/build-ipa.sh` để cài bằng SideStore/AltStore với **free Apple ID**:
  - Thêm `FreebandShareExtension` + **App Group** (`group.dev.cobanov.freeband`) đòi hỏi đăng ký thêm **entitlements** và **App ID thứ 2** (vẫn nằm trong giới hạn 3 App ID của Apple ID miễn phí, nhưng signer phải hỗ trợ viết lại App Group ID khi resign).
  - Vì vậy, **nên triển khai song song Manual Link Import ("Dán liên kết Google Maps")** trong `SearchOverlay` (không cần extension hay entitlement) để đảm bảo **luôn chạy được 100%** ngay cả khi môi trường resign không hỗ trợ App Groups.

### 2.2. Giới hạn public API của iOS Share Extension
- Apple **không** cung cấp public API để Share Extension tự ép mở app chính (cấm dùng `UIApplication.shared` workaround / responder-chain hack).
- Luồng chuẩn:
  1. Share Extension đọc URL / text từ `NSItemProvider`.
  2. Resolve Google Maps URL → lưu `ExternalLocationImport` vào App Group shared container (atomic write + dedup theo stable ID).
  3. Hiển thị xác nhận nhập thành công và đóng extension.
  4. Khi người dùng mở app chính (`scenePhase == .active` / cold launch), `ExternalImportStore` đọc queue, dọn các mục đã xử lý, và đưa vào `NavigationMapView`.

### 2.3. Quy tắc trích xuất tọa độ Google Maps URL (chống nhầm camera coords)
| Mẫu URL | Ý nghĩa tọa độ | Hành xử |
|---|---|---|
| `!3d<lat>!4d<lng>` | **Tọa độ ghim POI thật** (`placePin`) | Ưu tiên số 1 làm điểm đến / custom POI. |
| `q=<lat>,<lng>` / `query=<lat>,<lng>` / `ll=<lat>,<lng>` | Tọa độ ghim / dropped pin (`explicitCoordinate`) | Hợp lệ làm điểm đến. |
| `destination=<lat>,<lng>` | Điểm đến directions (`destination`) | Hợp lệ làm destination. |
| `origin=<lat>,<lng>` | Điểm xuất phát directions (`origin`) | Hợp lệ làm origin. |
| `waypoints=<p1\|p2>` | Điểm trung gian | Parse lưu trong model; báo rõ MapKit chỉ tính 1 origin → 1 destination mỗi request. |
| `@<lat>,<lng>,<zoom>z` | **Tọa độ tâm camera / viewport** (`cameraViewport`) | **KHÔNG** tự động dùng làm destination! Nếu chỉ có `@` + tên/địa chỉ → dùng `MKLocalSearch` để xác nhận. |
| `maps.app.goo.gl/...` / `goo.gl/maps/...` | Short URL | Resolve HTTP redirects qua `URLSession` (tối đa 5 redirect, timeout 8s, kiểm tra domain Google hợp lệ, **không scrape HTML**). |
| `travelmode=two_wheeler` / `bicycling` | Xe máy / xe đạp | Báo rõ Apple MapKit iOS 17 chưa hỗ trợ, yêu cầu người dùng chọn `Ô tô` / `Công cộng` / `Đi bộ`. |

---

## 3. Kiến trúc đề xuất (không viết lại MapView / Engine / Watch Alerts)

### Các file mới đề xuất (Shared giữa App & Share Extension)
1. **`ios/Freeband/UI/Navigation/ExternalImport/ExternalLocationImport.swift`**
   - Model `ExternalLocationImport` (ID ổn định, `sourceProvider`, `originalURL`, `resolvedURL`, `importType`, `placeName`, `formattedAddress`, `latitude`, `longitude`, `origin`, `destination`, `waypoints`, `travelMode`, `coordinateProvenance`, `status`, `importedAt`).
   - Enum `ExternalImportType` (`.place`, `.coordinate`, `.address`, `.directions`, `.unsupported`).
   - Enum `CoordinateProvenance` (`.placePin`, `.explicitCoordinate`, `.destination`, `.origin`, `.cameraViewport`, `.geocoded`, `.none`).
2. **`ios/Freeband/UI/Navigation/ExternalImport/GoogleMapsURLResolver.swift`**
   - `URLSession` redirect delegate (max 5 redirects, timeout 8s, allow-list domain `google.com`, `google.com.vn`, `maps.google.com`, `maps.app.goo.gl`, `goo.gl`).
   - Tách riêng: `!3d...!4d...`, `q=`, `query=`, `ll=`, `origin=`, `destination=`, `waypoints=`, `travelmode=`, và `@lat,lng`.
   - Hỗ trợ URL nằm lẫn trong plain text (regex trích URL đầu tiên hợp lệ).
   - Fallback `MKLocalSearch` khi chỉ có tên/địa chỉ tiếng Việt mà không có tọa độ ghim.
3. **`ios/Freeband/UI/Navigation/ExternalImport/ExternalImportQueue.swift`**
   - Pending import queue lưu atomic JSON trong App Group container (`group.dev.cobanov.freeband`), fallback an toàn nếu chưa cấu hình App Group.
   - Deduplication theo stable `importID` (hash của `resolvedURL` / tọa độ + tên).
4. **Target Share Extension (tùy chọn Phase 2 nếu xác nhận SideStore/AltStore hỗ trợ App Group):**
   - `ios/FreebandShareExtension/ShareViewController.swift` + `Info.plist` (`NSExtensionActivationRule` cho URL/WebURL/Text — **không dùng `TRUEPREDICATE`**).
   - Entitlements cho cả 2 target trong `ios/project.yml`.
5. **Tích hợp vào App chính:**
   - **`SearchOverlay.swift`**: thêm nút **"Dán liên kết Google Maps"** (chỉ đọc `UIPasteboard.general.string` khi người dùng chủ động nhấn — **không** đọc nền).
   - **`NavigationMapView.swift`**: thêm handler `handleExternalImport(_:)` tái sử dụng nguyên `openPlaceDetail(_:)` và `nav.enterRoutePreview(...)`, không recreate `Map`, không tự động bắt đầu dẫn đường hay gửi thông báo đồng hồ khi mới import.
   - **`PlaceDetailModels.swift` / `PlaceHeaderView`**: hiển thị nhãn nguồn nhỏ `"Từ Google Maps"` khi địa điểm được import.
   - **`NavigationCoordinator.swift`**: thêm overload `enterRoutePreview(origin:destination:preferredMode:userLocation:)` để hỗ trợ imported directions có sẵn điểm xuất phát.

---

## 4. Câu hỏi / Xác nhận trước khi triển khai
1. **Phạm vi triển khai:**
   - **Phương án A (Khuyên dùng an toàn nhất cho SideStore/AltStore):** Triển khai **đầy đủ** `ExternalLocationImport`, `GoogleMapsURLResolver`, `ExternalImportQueue`, **Manual Paste Import** trong `SearchOverlay`, Custom POI (`Từ Google Maps`), Route Import + `FreebandApp` consumer **+** tài liệu & file `FreebandShareExtension` target (chưa bắt buộc bật App Group nếu SideStore báo lỗi ký).
   - **Phương án B (Full target ngay):** Bật luôn target `FreebandShareExtension` + App Group entitlements trong `ios/project.yml` ngay trong lần push này để thử trực tiếp trên iPhone 11 qua Google Maps Share Sheet.
2. Khi đang trong **`Active Navigation`**, nếu người dùng import địa điểm mới: hiển thị **alert xác nhận** thay đổi điểm đến trước khi đổi tuyến.

Chờ bạn phê duyệt để chuyển sang triển khai và tạo đủ `SPRINT_01_6_IMPLEMENTATION.md` + `SPRINT_01_6_TEST_RESULTS.md`.

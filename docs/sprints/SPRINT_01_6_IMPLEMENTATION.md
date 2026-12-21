# Sprint 1.6 — Implementation Report (Phương án A)

- **Phạm vi:** Lõi Google Maps Link Import đầy đủ + Manual Paste Fallback trong `SearchOverlay` + Custom POI (`Từ Google Maps`) + Route Import + Atomic Queue sẵn sàng cho Share Extension (Phase 2).
- **Không thay đổi `ios/project.yml` entitlements / App Groups** để đảm bảo build unsigned `.ipa` trên GitHub Actions và cài đặt bằng SideStore/AltStore không gặp lỗi resign.

## Các file mới
1. `ios/Freeband/UI/Navigation/ExternalImport/ExternalLocationImport.swift`
   - Model `ExternalLocationImport`, `ExternalImportType`, `CoordinateProvenance`, `ExternalImportStatus`, `ExternalTravelMode`, `ExternalEndpoint`.
   - `asCustomMapPlace` tạo Custom POI dùng trực tiếp được trên bản đồ dù địa điểm không tồn tại trong Apple Maps database.
2. `ios/Freeband/UI/Navigation/ExternalImport/GoogleMapsURLResolver.swift`
   - Trích URL đầu tiên từ raw link hoặc plain text (`NSDataDetector`).
   - Allow-list domain Google Maps hợp lệ; resolve short URL (`maps.app.goo.gl`, `goo.gl/maps`) qua `URLSession` với **max 5 redirects**, **timeout 8s**, **không scrape HTML**.
   - Ưu tiên tọa độ ghim thật `!3d<lat>!4d<lng>` (`.placePin`), sau đó `q=/query=/ll=` (`.explicitCoordinate`), `origin=`/`destination=`.
   - **Không** tự động lấy `@<lat>,<lng>` (tâm camera) làm destination.
   - Fallback `MKLocalSearch` khi chỉ có tên/địa chỉ tiếng Việt.
3. `ios/Freeband/UI/Navigation/ExternalImport/ExternalImportQueue.swift`
   - Atomic JSON queue với stable ID deduplication; hỗ trợ App Group `group.dev.cobanov.freeband` và fallback an toàn về Application Support cho bản unsigned IPA.

## Các file đã cập nhật
1. `ios/Freeband/UI/Navigation/MapSearchModel.swift`: thêm `sourceLabel: String?` và initializer cho `MapPlaceResult`.
2. `ios/Freeband/UI/Navigation/PlaceDetailModels.swift`, `PlaceDetailViewModel.swift`, `PlaceDetailComponents.swift`: hiển thị nhãn nguồn `"Từ Google Maps"` cho Custom POI, giữ tên gốc từ Google Maps, không tạo dữ liệu giả.
3. `ios/Freeband/UI/Navigation/NavigationCoordinator.swift`: thêm `enterRoutePreview(origin:destination:preferredMode:userLocation:)`.
4. `ios/Freeband/UI/Navigation/SearchOverlay.swift`: thêm nút **"Dán liên kết Google Maps"** (chỉ đọc clipboard khi người dùng nhấn, không đọc nền).
5. `ios/Freeband/UI/Navigation/NavigationMapView.swift`: thêm `handleExternalImport(_:)`, alert xác nhận khi đang `activeNavigation`, thông báo rõ cho `two_wheeler`/`bicycling` và `waypoints`, tự đọc queue ở cold/warm launch (`onAppear` + `scenePhase == .active`).

## Tương thích
- Không dùng private API.
- Không đọc clipboard nền.
- Không gửi thông báo Redmi Watch 5 Active khi vừa import (chỉ gửi khi người dùng bắt đầu điều hướng).
- Không ảnh hưởng Bluetooth layer, Band, hay định dạng 3 dòng tiếng Việt thuần của Sprint 1.5.

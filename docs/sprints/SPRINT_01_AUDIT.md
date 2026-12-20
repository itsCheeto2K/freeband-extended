# Sprint 1 — Map Foundation Audit & Stabilization (`Stage A`)

> **Phạm vi:** Chỉ kiểm tra source code tĩnh (Stage A). Chưa chỉnh sửa mã nguồn ứng dụng.
> **Baseline commit:** `12bf571` (`Standardize native iOS 17 sheets and fix POI screen-space camera centering`)
> **Target device:** iPhone 11 (`414 × 896 pt`, `828 × 1792 px @2x`, Portrait, iOS 17+)
> **Môi trường audit:** Windows (không có Xcode / Simulator / Instruments — không thể chạy build hoặc đo FPS thực tế tại chỗ)

---

## A. Executive Summary

- **Tổng số tính năng audit:** **22** (`MAP-01` → `MAP-07`, `LOC-01` → `LOC-07`, `PERF-01` → `PERF-08`)
- **IMPLEMENTED:** **14**
- **PARTIAL:** **7** (`MAP-04`, `MAP-06`, `LOC-06`, `LOC-07`, `PERF-05`, `PERF-06`, `PERF-07`)
- **MISSING:** **1** (`PERF-08`)
- **UNSUPPORTED:** **0** (các giới hạn MapKit như Terrain, Cycling, Air Quality, Wildfires, Motorcycle routing đã được ẩn/thay thế, không nằm trong 22 hạng mục nền tảng)
- **UNKNOWN:** **0**
- **Stage B đã hoàn thành:**
  - `TASK-01` (`BUG-001`): Sửa xung đột `PlaceDetailSheet` vs. `SearchOverlay` bằng native `.fullScreenCover` + guard `!isSearchPresented`.
  - `TASK-03` (`LOC-06`): Cập nhật mô tả `NSLocationWhenInUseUsageDescription` và bật `UIBackgroundModes: location` trong `ios/project.yml`.
  - `TASK-06` (`LOC-07`): Bổ sung speed hysteresis (`>= 2.0 m/s` vào `gpsCourse`, `< 1.0 m/s` về `deviceHeading`).
- **Verification status:**
  - `VERIFIED`: **0** (chưa có unit/UI test cho module `UI/Navigation/`)
  - `STATIC_ONLY`: **20**
  - `UNTESTED`: **2** (`PERF-07`, `PERF-08`)
  - `FAILED`: **1 lỗi đã xác nhận** (`BUG-001` — `PlaceDetailSheet` chồng lấn `SearchOverlay` và bàn phím)

### Các blocker quan trọng nhất
1. **`BUG-001` (High — UI/Presentation conflict):** `PlaceDetailSheet` dùng native `.sheet` (`UISheetPresentationController`), còn `SearchOverlay` là inline view trong `ZStack`, và binding `.sheet` thiếu guard `!isSearchPresented` ở cả `get` lẫn `set`. Khi nhấn Search Bar lúc đang xem POI, sheet và bàn phím chồng lấn với Search View.
2. **`LOC-06` / `PERF-08` (High — Background & Permissions):** `ios/project.yml` chưa bật `UIBackgroundModes: location` và `NSLocationWhenInUseUsageDescription` chỉ mô tả gửi vị trí lên band (chưa mô tả bản đồ/dẫn đường). Chưa hỗ trợ dẫn đường nền khi khóa màn hình.
3. **`MAP-04` (Medium — Compass real-time rotation):** Sau khi ngưng ghi `@State cameraHeading` ở `.onMapCameraChange(.continuous)` để tối ưu hiệu năng (`048091c`), kim la bàn `MapCompassButton` chỉ cập nhật khi `.onEnd` (sau khi người dùng thả tay), không xoay real-time trong lúc đang xoay 2 ngón.
4. **`PERF-08` (High — Thiếu test suite cho Navigation):** `ios/tests/` chưa có bất kỳ test nào cho `shortestAngleDelta`, `RouteOption` deduplication, `computeETALabelPlacements`, hay `focusCamera`.

---

## B. Feature Audit Matrix (22 tính năng)

| ID | Feature | Impl | Verify | Source & Symbol | Existing behavior | Missing / Known issues | Regression risk | Recommended action |
|---|---|---|---|---|---|---|---|---|
| `MAP-01` | Fullscreen Map | IMPLEMENTED | STATIC_ONLY | `NavigationMapView.swift` (`body`, `.ignoresSafeArea(edges: .top)`) | Map tràn lên sau vùng notch `48 pt`, floating UI nằm trong overlay `ZStack`, không co giãn `MapView`. | Chưa đo safe area trên iPhone thật khi xoay/Dynamic Type. | Low | Giữ nguyên; kiểm thử trên iPhone 11. |
| `MAP-02` | Map Gestures | IMPLEMENTED | STATIC_ONLY | `NavigationMapView.swift` (`Map`, `.simultaneousGesture(DragGesture)`) | Hỗ trợ Pan, Pinch zoom, Rotate, Tilt mặc định của MapKit; drag thoát `isFollowingUser`. | Chưa kiểm chứng độc lập trên iPhone thật xem `simultaneousGesture` có ảnh hưởng gesture pinch/rotate không. | Low | Kiểm thử thực tế trên thiết bị. |
| `MAP-03` | Map Types | IMPLEMENTED | STATIC_ONLY | `MapPreferences.swift`, `MapLayersSheet.swift` (`MapStyleOption`) | `standard`, `imagery`, `hybrid` lưu bằng `@AppStorage`; đổi style không reset `position`. | Không có base map Terrain riêng (giới hạn MapKit). | Low | Giữ nguyên. |
| `MAP-04` | Compass & North Reset | PARTIAL | STATIC_ONLY | `FloatingMapButton.swift` (`MapCompassButton`), `NavigationMapView.swift` (`resetCompassHeading`) | Nhấn reset `heading = 0` giữ nguyên tâm/zoom/pitch. | Kim la bàn chỉ cập nhật tại `.onEnd`, không xoay real-time trong lúc kéo 2 ngón tay (hệ quả của việc bỏ `@State cameraHeading` ở `.continuous`). | Low | Tách `MapCompassButton` sang UIKit/callback như `HeadingConeUIView` để xoay 60 FPS không rebuild parent. |
| `MAP-05` | Recenter User Location | IMPLEMENTED | STATIC_ONLY | `FloatingMapButton.swift` (`RecenterLocationButton`), `NavigationMapView.swift` (`recenterOnUser`) | Đưa camera về `location.lastLocation` ở `1200 m`, bật lại `isFollowingUser`; gọi `location.start()` nếu chưa có fix. | Chưa hiện thông báo rõ nếu nhấn khi đang `.denied` ngoài banner phía trên. | Low | Giữ nguyên; test thực tế. |
| `MAP-06` | Camera & Viewport Management | PARTIAL | STATIC_ONLY | `NavigationMapView.swift` (`focusCamera`, `fitCameraToRoutePreview`) | Bỏ hardcode `-0.0018`, dùng screen-space + FOV `30°` + heading; Route Preview dùng padding bất đối xứng `19%` / `40%`. | (1) `RoutePreviewSheet` đang là native `.sheet` có 2 detent (`.fraction(0.37)` và `.medium`), nhưng `fitCameraToRoutePreview()` chưa tự cập nhật khi đổi detent. (2) Chưa kiểm chứng FOV thực tế của Apple Maps ở mức pitch != 0°. (3) Liên quan `BUG-001`. | Medium | Xác minh thực tế trên iPhone 11; bổ sung unit test cho toán `focusCamera`. |
| `MAP-07` | Traffic Layer | IMPLEMENTED | STATIC_ONLY | `MapPreferences.swift` (`showsTraffic`), `MapLayersSheet.swift` | Bật/tắt `showsTraffic` thật của MapKit trên `standard`/`hybrid`; ghi chú rõ khi ở `imagery`. | Không có dữ liệu traffic trên `imagery` (giới hạn MapKit). | Low | Giữ nguyên. |
| `LOC-01` | Blue Location Dot | IMPLEMENTED | STATIC_ONLY | `UserLocationMarker.swift` (`UserLocationMarker`), `NavigationMapView.swift` (`Annotation`) | Chấm xanh `#4285F4` (`20 pt`, viền trắng `2.5 pt`) bám đúng `userLoc.coordinate`; ẩn khi `.permissionDenied`/`.unavailable`; chuyển xám khi `.stale`. | Không dùng `UserAnnotation()` nên không bị `.tint(.textPrimary)` trắng. | Low | Giữ nguyên. |
| `LOC-02` | Heading Cone | IMPLEMENTED | STATIC_ONLY | `NavigationLocationManager.swift` (`shortestAngleDelta`, `NavigationHeadingManager`), `UserLocationMarker.swift` (`HeadingConeUIView`) | Unwrapped continuous angle, deadband `1.5°`, `UIImage` pre-rendered xoay bằng `CADisplayLink` (`tau = 0.085 s`), auto-pause khi `|Δ| < 0.08°`. | Chưa kiểm chứng thực đo độ mượt và nhiệt/pin trên iPhone 11. | Medium | Thêm unit test cho `shortestAngleDelta`; test xoay 359°↔1° trên máy thật. |
| `LOC-03` | GPS Accuracy Circle | IMPLEMENTED | STATIC_ONLY | `NavigationMapView.swift` (`MapCircle(center:radius:)`) | Dùng `horizontalAccuracy` thực tế tính bằng **mét** (sàn `8 m`); chỉ hiện khi `.active`/`.lowAccuracy`. | Chưa kiểm chứng hiển thị trực quan khi bật Reduced Accuracy (`> 1000 m`). | Low | Giữ nguyên. |
| `LOC-04` | Real-time Location Tracking | IMPLEMENTED | STATIC_ONLY | `NavigationLocationManager.swift` (`NavigationLocationManager`) | `kCLLocationAccuracyBest`, `kCLDistanceFilterNone`, `headingOrientation = .portrait`, 1 instance duy nhất trong `NavigationMapView`, `stop()` ở `onDisappear`. | Lưu ý `PhoneLocation.swift` (của Band) có 1 `CLLocationManager` riêng chạy `HundredMeters` theo yêu cầu 1-shot — tách biệt rõ. | Low | Giữ nguyên. |
| `LOC-05` | Weak GPS & Signal Loss | IMPLEMENTED | STATIC_ONLY | `NavigationLocationManager.swift` (`recomputeLocationState`, `stalenessTimer`) | Lọc `horizontalAccuracy < 0`, phân loại `.lowAccuracy` (`> 50 m`), `.stale` (`> 30 s`), `.permissionDenied`, `.unavailable`. | Chưa chặn nhảy vọt tọa độ bất thường (speed/jump outlier filter) khi tín hiệu GPS dội đa đường. | Low | Tùy chọn bổ sung outlier filter ở Stage B nếu test thực tế thấy nhảy. |
| `LOC-06` | Location Permissions | PARTIAL | STATIC_ONLY | `NavigationLocationManager.swift`, `ios/project.yml:34,44` | Xử lý `notDetermined`, `authorizedWhenInUse`, `authorizedAlways`, `denied`, `restricted`, `reducedAccuracy`, `fullAccuracy`. | (1) `NSLocationWhenInUseUsageDescription` trong `project.yml` chưa mô tả Navigation/Map. (2) Chưa có `UIBackgroundModes: location` cho dẫn đường nền khi khóa màn hình. | Medium | Cập nhật mô tả quyền trong `project.yml` và thêm `location` background mode nếu cần dẫn đường nền. |
| `LOC-07` | Heading Source Management | PARTIAL | STATIC_ONLY | `NavigationLocationManager.swift` (`HeadingSource`, `updateDeviceHeading`, `updateGPSCourse`) | Phân biệt `deviceHeading`, `gpsCourse`, `cameraHeading`; ưu tiên `trueHeading` fallback `magneticHeading`; chuyển sang `gpsCourse` khi Active Navigation & `speed >= 1.8 m/s`. | Chưa xử lý bù độ lệch từ (magnetic declination) khi fallback `trueHeading → magneticHeading`; chưa có hysteresis rời `gpsCourse` theo thời gian. | Low | Bổ sung hysteresis nhỏ (ví dụ `speed < 1.0 m/s` để quay về `deviceHeading`). |
| `PERF-01` | Heading Rendering Performance | IMPLEMENTED | STATIC_ONLY | `NavigationLocationManager.swift`, `UserLocationMarker.swift` (`HeadingConeUIView`) | Zero `@Published` churn; `UIImage` tĩnh + `CADisplayLink` + `CATransform3DMakeRotation`; không rebuild `MapView` hay `Path`. | Cần xác nhận bằng Instruments (`Animation Hitches`, `SwiftUI`) trên iPhone 11 thật. | Low | Đo thực tế trên Release build. |
| `PERF-02` | POI Bottom Sheet Performance | IMPLEMENTED | STATIC_ONLY | `PlaceDetailSheet.swift`, `RoutePreviewSheet.swift`, `MapLayersSheet.swift`, `SavedPlacesSheet.swift` | Cả 4 sheet dùng native iOS 17 `.sheet` + `.presentationDetents` + `.presentationCornerRadius(24)` (chạy trên `UISheetPresentationController`). | Cần sửa `BUG-001` (xung đột `.sheet` với inline `SearchOverlay`). | Medium | Sửa `BUG-001` ở Stage B. |
| `PERF-03` | MapView Lifecycle | IMPLEMENTED | STATIC_ONLY | `NavigationMapView.swift` (1 instance `Map` duy nhất) | Một `Map` duy nhất xuyên suốt 6 mode; không tạo lại khi đổi mode, GPS, heading hoặc sheet detent. | `NavigationMapView` vẫn có `@EnvironmentObject private var model: AppModel` — cập nhật BLE trên `AppModel` có thể re-evaluate `NavigationMapView.body`. | Medium | Tách reference `AppModel` sang action closure/helper hoặc child view không bọc `Map`. |
| `PERF-04` | Duplicate Markers & Route Labels | IMPLEMENTED | STATIC_ONLY | `NavigationCoordinator.swift` (`RouteOption`, `deduplicateRoutes`, `computeETALabelPlacements`), `NavigationMapView.swift` | `RouteOption` ID ổn định; deduplicate theo hình học (`distance ratio < 5%`, `avgSep < 60 m`); selected route render 1 lần; ETA label kiểm tra va chạm 5 điểm neo. | Ngưỡng `latThreshold`/`lonThreshold` là ước lượng theo span — chưa test trường hợp bản đồ xoay `45°`–`90°` hoặc 3 tuyến chụm. | Low | Viết unit test và test trên iPhone 11. |
| `PERF-05` | Camera Stability | PARTIAL | STATIC_ONLY | `NavigationMapView.swift` (`suppressNextPanExit`, `isFollowingUser`) | Tránh feedback loop khi pan tay; chỉ focus lại khi chọn POI / đổi detent (trừ `.expanded`) / bấm Recenter. | Cần test kỹ race condition giữa `suppressNextPanExit` (reset ở `.onEnd`) và người dùng bắt đầu kéo ngay trong lúc camera đang bay. | Low | Kiểm thử thực tế trên thiết bị. |
| `PERF-06` | Resource Management | PARTIAL | STATIC_ONLY | `NavigationLocationManager.swift`, `PlaceDetailViewModel.swift`, `NavigationCoordinator.swift` | Hủy `Task` cũ khi chọn POI/route mới; dừng `CADisplayLink` khi settle & detach; `stop()` location khi `onDisappear`. | `NavigationMapView` gọi `lookAroundScene` song song ở cả `PlaceDetailViewModel` và `requestLookAround()` (Map Layers); chưa có cache `MKLookAroundScene` nhỏ theo tọa độ. | Low | Gộp hoặc cache nhẹ khi có thời gian sau Stage B. |
| `PERF-07` | Release Build Validation | PARTIAL | UNTESTED | `.github/workflows/build-ipa.yml`, `ios/tools/build-ipa.sh` | Build unsigned Release `.ipa` tự động trên `macos-latest` qua GitHub Actions (`CODE_SIGNING_ALLOWED=NO`). | Chưa có test/typecheck step trong CI, chưa đo Release build với Instruments trên iPhone 11 thật. | Low | Thêm bước chạy unit tests Swift vào workflow ở giai đoạn sau. |
| `PERF-08` | Real-world Navigation Validation | MISSING | UNTESTED | `ios/tests/` (chỉ có `protocol`, `activity`, `ingest`, `analytics`, `keystore`) | Chưa có unit test, UI test hay test plan thực nghiệm cho module `UI/Navigation/`. | Thiếu test cho GPS di chuyển, heading, mất mạng, khóa màn hình, pin lâu dài. | High | Tạo bộ test nhẹ trên Mac/CI cho `shortestAngleDelta`, deduplication, label collision, camera math + checklist test iPhone 11 thật. |

---

## C. Current Architecture

```mermaid
flowchart TD
    App["FreebandApp / RootView"] --> Router["AppRouter (@Published tab, hidesTabBar)"]
    App --> Model["AppModel (BLE / notify)"]
    App --> NavView["NavigationMapView (single Map instance)"]

    NavView --> LocMgr["NavigationLocationManager (@Published lastLocation, locationState)"]
    LocMgr --> HeadMgr["NavigationHeadingManager (0 @Published; callback)"]
    HeadMgr --> Cone["HeadingConeUIView (UIImage + CADisplayLink + CALayer.transform)"]

    NavView --> SearchM["MapSearchModel (MKLocalSearchCompleter + MKLocalPointsOfInterestRequest + UserDefaults)"]
    NavView --> Prefs["MapPreferences (@AppStorage mapStyle, traffic, 3D, POI)"]
    NavView --> PlaceVM["PlaceDetailViewModel (MKMapItemRequest + LookAround)"]
    NavView --> Coord["NavigationCoordinator (state machine: 6 modes + MKDirections + watch notify)"]

    NavView -. "native .sheet (modal UIKit)" .-> PlaceSheet["PlaceDetailSheet"]
    NavView -. "native .sheet (modal UIKit)" .-> RouteSheet["RoutePreviewSheet"]
    NavView -. "native .sheet (modal UIKit)" .-> LayersSheet["MapLayersSheet"]
    NavView -. "native .sheet (modal UIKit)" .-> SavedSheet["SavedPlacesSheet"]
    NavView -. "inline ZStack (CONFLICTS with .sheet -> BUG-001)" .-> SearchOV["SearchOverlay"]
```

### State Ownership
- **Screen mode:** `NavigationCoordinator.mode` (`exploring`, `placeDetail`, `calculatingRoute`, `routePreview`, `activeNavigation`, `arrived`)
- **Tab bar visibility:** `AppRouter.hidesTabBar` (đồng bộ qua `.onChange(of: nav.mode)`)
- **Location:** `NavigationLocationManager` (`lastLocation`, `locationState`, `authorizationStatus`, `accuracyAuthorization`)
- **Heading:** `NavigationHeadingManager` (callback trực tiếp, **0 `@Published`**)
- **Camera:** `NavigationMapView` (`@State position`, `currentCamera`, `cameraHeading` chỉ cập nhật ở `.onEnd`, `mapViewportSize`, `mapSafeAreaInsets`)
- **POI Detail:** `PlaceDetailViewModel` (`selectedPlace`, `placeDetails`, `lookAroundScene`, `sheetDetent`)
- **Search / History / Saved Places:** `MapSearchModel` (`UserDefaults`)
- **Saved Trips & Routing:** `NavigationCoordinator` (`UserDefaults` + `@AppStorage`)
- **Map Style Preferences:** `MapPreferences` (`@AppStorage`)
- **Bluetooth / Watch Notify:** `AppModel` (`notify(_:title:body:)`)

---

## D. Technical Debt

| ID | Mức độ | Vấn đề | Bằng chứng |
|---|---|---|---|
| **`BUG-001`** | **High** | `PlaceDetailSheet` (native `.sheet`) chồng lấn với `SearchOverlay` (inline `ZStack`) và bàn phím khi nhấn Search Bar lúc đang mở POI. | `NavigationMapView.swift:346-363, 398-407` |
| `TD-01` | **High** | Thiếu test suite cho toàn bộ logic `UI/Navigation/` (`shortestAngleDelta`, route dedup, ETA collision, camera math). | `ios/tests/` không có folder `navigation`. |
| `TD-02` | **Medium** | `ios/project.yml` chưa bật `UIBackgroundModes: location` và text `NSLocationWhenInUseUsageDescription` chỉ đề cập Band. | `ios/project.yml:34, 44` |
| `TD-03` | **Medium** | `NavigationMapView` quan sát `@EnvironmentObject AppModel` trực tiếp → thay đổi BLE/sync/battery có thể re-evaluate `body` của màn hình bản đồ. | `NavigationMapView.swift:11` |
| `TD-04` | **Low** | `MapCompassButton` chỉ xoay ở `.onEnd`, không xoay real-time khi người dùng đang xoay bản đồ bằng 2 ngón. | `NavigationMapView.swift:158-167` |
| `TD-05` | **Low** | Thiếu hysteresis khi chuyển đổi `gpsCourse` ↔ `deviceHeading` quanh ngưỡng `speed = 1.8 m/s`. | `NavigationLocationManager.swift:72-79, 267-273` |

---

## E. Proposed Implementation Backlog (cho Stage B — chưa thực hiện)

| Task ID | Feature | Vấn đề | Giải pháp đề xuất | File dự kiến | Complexity |
|---|---|---|---|---|---|
| **`TASK-01`** | `BUG-001` | `PlaceDetailSheet` chồng lấn `SearchOverlay` & bàn phím | Guard `!isSearchPresented` ở cả `get` lẫn `set` của `.sheet` binding cho `PlaceDetailSheet`; chuyển `SearchOverlay` sang native iOS 17 `.fullScreenCover` (tách thời điểm dismiss sheet trước khi present cover để tránh UIKit warning). Hủy search tự khôi phục POI cũ & detent, chọn POI mới thay thế POI cũ. | `NavigationMapView.swift` | **S** |
| **`TASK-02`** | `PERF-08` | Chưa có unit test cho core logic bản đồ | Tách hàm thuần (pure math) hoặc thêm Swift harness trong `ios/tests/navigation/` test: `shortestAngleDelta`, route deduplication, ETA label collision, và `focusCamera` offset. | `ios/tests/navigation/` | **M** |
| **`TASK-03`** | `LOC-06` | Mô tả quyền vị trí & thiếu background location mode | Cập nhật `NSLocationWhenInUseUsageDescription` trong `ios/project.yml`; bổ sung `location` vào `UIBackgroundModes` nếu chốt yêu cầu dẫn đường khi khóa màn hình. | `ios/project.yml` | **S** |
| **`TASK-04`** | `MAP-04` | Kim la bàn không xoay real-time khi xoay bản đồ | Tách `MapCompassButton` dùng UIKit/callback từ `NavigationHeadingManager.onStateChanged` (tương tự `HeadingConeUIView`) để xoay 60 FPS không rebuild parent. | `FloatingMapButton.swift`, `NavigationMapView.swift` | **S** |
| **`TASK-05`** | `PERF-03` | `NavigationMapView` subscribe toàn bộ `AppModel` | Tách phần gửi notify watch qua closure/weak reference hoặc bridge nhỏ để thay đổi BLE/battery trên `AppModel` không re-render `Map`. | `NavigationMapView.swift` | **S** |
| **`TASK-06`** | `LOC-07` | Thiếu hysteresis `gpsCourse` ↔ `deviceHeading` | Thêm vùng trễ tốc độ (`>= 2.0 m/s` vào `gpsCourse`, `< 1.0 m/s` về `deviceHeading`). | `NavigationLocationManager.swift` | **S** |

---

## F. Testing Plan

### Thực hiện được trong môi trường hiện tại (Windows / CI)
- Static audit & code review.
- GitHub Actions `macos-latest`: build unsigned Release `.ipa` (`build-ipa.yml`).
- (Sau `TASK-02`) Chạy Swift test harness cho pure math (`shortestAngleDelta`, dedup, collision, camera offset) trên CI.

### Bắt buộc kiểm thử trên iPhone 11 thật (`414 × 896 pt`, iOS 17+)
- **BUG-001:** Mở POI Detail ở Medium → nhấn Search Bar → kiểm tra bàn phím & Search View không chồng lấn → nhấn Back → khôi phục đúng POI & detent.
- **Heading (`LOC-02`, `PERF-01`):** Xoay chậm 20°, xoay nhanh 90°, xoay qua 359°↔1°, xoay 10 giây liên tục; kiểm tra không quay 360° và không lag.
- **POI Sheet (`PERF-02`):** Kéo lên/xuống giữa Collapsed / Medium / Large 20 lần khi GPS & heading đang cập nhật.
- **Route Preview (`MAP-06`, `PERF-04`):** Kiểm tra route có nhiều lựa chọn cùng ETA, xoay bản đồ, kiểm tra điểm đi/đến không bị che bởi top panel hoặc bottom sheet.
- **Thực địa (`PERF-08`):** Di chuyển ngoài trời với GPS yếu, mất mạng, khóa màn hình, theo dõi pin & thông báo Redmi Watch 5 Active.

---

## G. Sprint 1 Readiness

**Kết luận: `READY WITH BLOCKERS`**

- **Lý do:** Nền tảng bản đồ (`Map`, `Blue Dot`, `CADisplayLink Heading Cone`, `native iOS 17 sheets`, `POI search`, `Route Preview`) đã có implementation thực tế sạch và đồng nhất.
- **Blocker cần xử lý ngay đầu Stage B:**
  1. **`TASK-01` (`BUG-001`)** — xung đột `.sheet` và `SearchOverlay`.
  2. **`TASK-02` (`PERF-08`)** — bổ sung test cho pure math để chống regression.
  3. **`TASK-03` (`LOC-06`)** — hoàn thiện mô tả quyền vị trí (và background mode nếu cần).

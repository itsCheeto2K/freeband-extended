# Sprint 1.7 — `RoutingProvider` Architecture Design

> **Thiết kế dựa trên sơ đồ `kientruc.svg`**, giữ nguyên 100% Apple MapKit UI, Search, POI Detail, Plus Code, Google Maps URL Import, GPS/Heading Cone, Camera Management, `ActiveNavigationView`, và `WatchNavigationAlertEngine` (Redmi Watch 5 Active).

---

## 1. Luồng kiến trúc
```
iOS Application (Apple MapKit UI)
        │
RoutingProvider Protocol (Provider Selection)
   ├── AppleRoutingProvider    (Ô tô · Đi bộ · Công cộng)
   └── ValhallaRoutingProvider (Xe máy — polyline6 + structured maneuver.type)
        │
NormalizedRoute / NormalizedRouteLeg / NormalizedManeuver
        │
Navigation Engine (GPS · Progress along geometry · Off-route · Rerouting)
        │
VietnameseManeuverFormatter → Redmi Watch 5 Active (3 dòng thuần, không emoji)
```

## 2. Các kiểu dữ liệu chuẩn hóa
- **`RoutingCapabilities`:** `supportsAlternateRoutes`, `supportsAvoidTolls`, `supportsAvoidHighways`, `supportsMotorcycle`, `supportsLiveTraffic`.
- **`RoutingError`:** `noGPS`, `providerUnavailable`, `noRouteFound`, `unsupportedMode`, `networkTimeout`, `invalidResponse`.
- **`NormalizedManeuver`:** `id`, `typeCode` (Int — structured maneuver code), `instruction` (formatted Vietnamese), `streetNames: [String]`, `beginShapeIndex: Int`, `endShapeIndex: Int`, `distanceMeters`, `endCoordinate`.
- **`NormalizedRouteLeg`:** `distanceMeters`, `durationSeconds`, `maneuvers: [NormalizedManeuver]`.
- **`NormalizedRoute`:** `id` (stable hash), `providerID` (`"apple_mapkit"` | `"valhalla"`), `transportMode`, `polyline: MKPolyline` (**decode `polyline6` cho Valhalla — không dùng `polyline5`!**), `distanceMeters`, `durationSeconds`, `legs`, `summaryName`, `dataProvenance`.

## 3. Quy tắc Navigation & Rerouting bắt buộc
1. **Không dùng `maneuver.length` trực tiếp làm khoảng cách còn lại đến điểm rẽ** — phải chiếu vị trí GPS hiện tại lên geometry dọc tuyến đường (`shape` / `MKPolyline`).
2. **Rerouting giữ nguyên provider & profile** của phiên điều hướng hiện tại (xe máy reroute bằng Valhalla, **không bao giờ** âm thầm fallback sang `AppleRoutingProvider` ô tô).
3. Nếu server Valhalla mất kết nối giữa chuyến: giữ tuyến hiện tại nếu còn hợp lệ và hiện lỗi không thể tính lại.
4. **`VietnameseManeuverFormatter`** map trực tiếp `maneuver.type` (Valhalla) + `street_names` thô từ OSM thành 3 dòng tiếng Việt thuần:
   ```
   50m
   Rẽ phải
   Huỳnh Văn Bánh
   ```
   Không emoji, không mũi tên Unicode, không phụ thuộc translation API.

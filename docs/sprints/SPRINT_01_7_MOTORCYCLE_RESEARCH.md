# Sprint 1.7 — Motorcycle Routing Feasibility Report

> **Trạng thái:** Nghiên cứu hoàn tất — **chưa chỉnh sửa source code**, chờ người dùng phê duyệt trước khi tích hợp provider bên ngoài.
> **Target:** iOS 17+, iPhone 11 (`414 × 896 pt`), điều hướng xe máy tại Việt Nam + thông báo **Redmi Watch 5 Active**.

---

## 1. Native Apple MapKit Support

Theo tài liệu Apple MapKit (iOS 17, 18 và SDK mới hơn):
- `MKDirectionsTransportType` **không có** chế độ định tuyến dành riêng cho xe máy (`motorcycle` / `two_wheeler`).
- Các chế độ duy nhất được hỗ trợ: `.automobile`, `.walking`, `.transit`, `.cycling`, `.any`.
- **Kết luận:** Không thể triển khai motorcycle routing thật chỉ bằng Apple MapKit. Không được đổi icon ô tô/xe đạp thành xe máy hay nhân hệ số ETA giả.

---

## 2. So sánh các phương án định tuyến xe máy cho Việt Nam

| Tiêu chí | MapKit `.automobile` (`avoidHighways`/`avoidTolls`) | **OSM + Valhalla (`motorcycle` / `motor_scooter`)** | GraphHopper (`motorcycle` custom model) | Google Routes API (`TWO_WHEELER`) |
|---|---|---|---|---|
| **Hỗ trợ xe máy thật** | Không (luật ô tô) | **Có** (profile `motorcycle` & `motor_scooter`) | **Có** (cần custom model hoặc bản OSM) | **Có** (chuyên biệt `TWO_WHEELER`) |
| **Chặn cao tốc / đường cấm xe máy** | Chỉ `highwayPreference = .avoid`, **không đảm bảo** tránh cầu/hầm cấm xe máy | Theo tag OSM (`motorcycle=no`, `motor_vehicle=no`, `motorway=no`) | Theo tag OSM + custom model rules | Rất tốt (dữ liệu thực tế + Google community) |
| **Đường một chiều & turn restrictions** | Tốt (cho ô tô) | Tốt (theo OSM `oneway`, `restriction=*`, `oneway:motorcycle`) | Tốt (theo OSM) | Rất tốt |
| **Hẻm nhỏ tại Việt Nam** | Trung bình–khá (chủ yếu trục ô tô) | **Rất tốt ở TP.HCM / Hà Nội** (OSM `highway=residential`/`service`/`alley`) | Tốt (tương đương OSM) | Xuất sắc (độ phủ hẻm VN cao nhất) |
| **Cầu/hầm hạn chế phương tiện** | Không phân biệt xe máy | Tốt **nếu** OSM đã gắn tag `motorcycle=no` | Tốt **nếu** OSM đã gắn tag | Rất tốt |
| **Turn-by-turn & tên đường** | Có (từ `MKDirections`) | **Có** (tiếng Việt `language: "vi-VN"`, đầy đủ street name + maneuver type) | Có (tiếng Việt, đầy đủ maneuver) | Có (rất chuẩn tại VN) |
| **Độ chính xác ETA** | Theo ô tô (sai lệch khi kẹt xe/hẻm) | Khá tốt (tính riêng tốc độ xe máy/scooter, **chưa có live traffic**) | Khá (tĩnh, chưa có live traffic) | **Rất cao** (có live traffic) |
| **Alternative routes** | Có | **Có** (`alternates: 2`) | Có | Có |
| **Automatic rerouting** | Có (gọi lại API) | Có (gọi lại API, rất nhanh < 50–150 ms) | Có | Có |
| **Chi phí API** | Miễn phí (kèm iOS) | **Miễn phí** (open-source MIT) | Miễn phí tự host; cloud API có giới hạn/trả phí | **Trả phí** theo request (sau hạn mức miễn phí) |
| **Hosting / Hạ tầng** | Không cần | Tự host Docker (chỉ cần bản đồ VN ~300–500 MB RAM/disk) | Tự host Docker Java (RAM cao hơn Valhalla) | Không cần (managed cloud) |
| **License dữ liệu** | Apple Maps Terms | **MIT** (Valhalla) + **ODbL** (OpenStreetMap — cần ghi công OSM) | Apache 2.0 + ODbL | Google Maps Platform ToS (cấm vẽ polyline Google lên MapKit nếu không tuân thủ ToS!) |
| **Tương thích vẽ lên Apple MapKit** | Native | **100% tương thích** (vẽ `MKPolyline` + giữ nguyên toàn bộ UI MapKit) | 100% tương thích | **Hạn chế ToS** (Google không cho phép hiển thị kết quả Routes API trên nền bản đồ đối thủ như Apple Maps) |

---

## 3. Đánh giá chuyên sâu cho Việt Nam

### Vì sao **OpenStreetMap + Valhalla (`motor_scooter`)** là lựa chọn open-source tốt nhất?
1. **Profile `motor_scooter` đúng thực tế Việt Nam:** Valhalla phân biệt rõ `motor_scooter` (xe tay ga/xe số phổ thông: tránh cao tốc, ưu tiên tốc độ đô thị VN, đi được hẻm/đường hẹp) và `motorcycle` (mô tô phân khối lớn).
2. **Tiếng Việt native:** Hỗ trợ `language: "vi-VN"` trả về tên đường + chỉ dẫn rẽ tự nhiên để chuyển thẳng vào `WatchNotificationFormatter` (3 dòng thuần cho Redmi Watch 5 Active).
3. **Nhẹ & miễn phí:** Dữ liệu `vietnam-latest.osm.pbf` (Geofabrik) chỉ ~250–350 MB. Một container Docker Valhalla cho riêng Việt Nam chạy tốt trên VPS nhỏ hoặc máy cá nhân (tối thiểu 2 GB RAM, phản hồi < 100 ms).
4. **Không vướng Google ToS:** Kết hợp **tự do** với nền bản đồ **Apple MapKit** hiện tại, không lo vi phạm điều khoản Google Maps Platform khi không dùng Google Maps SDK để render.

### Giới hạn cần lưu ý với Valhalla + OSM
- **Không có live traffic** mặc định (ETA dựa trên tốc độ thiết kế OSM + profile xe máy).
- **Chất lượng phụ thuộc cộng đồng OSM:** Ở TP.HCM, Hà Nội, Đà Nẵng rất tốt; ở vùng nông thôn/đường mới mở, tag `motorcycle=no` hoặc biển cấm rẽ có thể chưa cập nhật kịp.
- **Cần backend nhỏ tự host** (tuyệt đối không phụ thuộc public demo server `valhalla1.openstreetmap.de` cho production vì có rate limit và không đảm bảo SLA).

---

## 4. Kiến trúc đề xuất (`RoutingProvider` Abstraction)

Giữ nguyên **100%** UI MapKit, Search, POI Detail, Plus Code, Google Maps URL Import, GPS/Heading Cone, Camera Management, `ActiveNavigationView`, và `WatchNavigationAlertEngine` (Redmi Watch 5 Active).

```swift
// Unified normalized route model independent of MapKit or Valhalla
struct NormalizedManeuver: Identifiable, Equatable {
    let id: Int
    let instruction: String
    let streetName: String
    let distanceMeters: CLLocationDistance
    let endCoordinate: CLLocationCoordinate2D
}

struct NormalizedRoute: Identifiable, Equatable {
    let id: String
    let providerName: String        // "Apple MapKit" | "Valhalla"
    let transportMode: PlaceTransportMode
    let polyline: MKPolyline
    let distanceMeters: CLLocationDistance
    let expectedTravelTime: TimeInterval
    let summaryName: String
    let maneuvers: [NormalizedManeuver]
}

protocol RoutingProvider {
    func calculateRoutes(
        from origin: CLLocationCoordinate2D,
        to destination: CLLocationCoordinate2D,
        mode: PlaceTransportMode,
        avoidTolls: Bool,
        avoidHighways: Bool,
        alternates: Bool
    ) async throws -> [NormalizedRoute]
}
```

- **`MapKitRoutingProvider`**: bọc `MKDirections` hiện tại cho `.automobile`, `.walking`, `.transit`.
- **`ValhallaRoutingProvider`**: gọi POST `/route` đến endpoint Valhalla do người dùng cấu hình (có thể bật/tắt trong Settings, fallback an toàn sang MapKit nếu chưa cấu hình server hoặc mất kết nối).
- **`NavigationCoordinator`**: chỉ làm việc với `[NormalizedRoute]` và `NormalizedManeuver`.

---

## 5. Proof-of-Concept Test Plan (nếu được phê duyệt)
1. Dựng container Valhalla chỉ với dữ liệu `vietnam-latest.osm.pbf` (Geofabrik).
2. Test 5 tuyến thực tế tại Việt Nam:
   - Tuyến đi qua trục có cao tốc song song (kiểm tra `motor_scooter` có tránh cao tốc thật không).
   - Tuyến có hầm/cầu cấm xe máy (ví dụ: hầm Thủ Thiêm / cầu vượt cấm xe máy ở TP.HCM).
   - Tuyến qua hẻm nhỏ & đường một chiều.
   - Tuyến đường dài tỉnh (Đồng Tháp / TP.HCM).
   - So sánh `distance`, `ETA`, tên đường tiếng Việt, và maneuver với Google Maps thực tế.
3. Gắn `ValhallaRoutingProvider` vào `RoutePreviewSheet` (mặc định tắt hoặc yêu cầu nhập URL server cá nhân).

---

## 6. Backlog đề xuất (chờ phê duyệt trước khi làm)
- **`R-01` (S):** Tạo `RoutingProvider` protocol + `NormalizedRoute` / `NormalizedManeuver` + `MapKitRoutingProvider` (không đổi hành vi hiện tại).
- **`R-02` (M):** Thêm `ValhallaRoutingProvider` (decode Valhalla polyline6 → `MKPolyline`, parse `legs[0].maneuvers` tiếng Việt `vi-VN`, thêm cấu hình endpoint URL).
- **`R-03` (S):** Bổ sung chế độ `Xe máy` trong `TransportModeSelector` (chỉ bật khi `Valhalla` đã được cấu hình & kiểm chứng hoạt động; nếu không, giữ ẩn/disable rõ ràng).
- **`R-04` (S):** Nối `NormalizedManeuver` thẳng vào `WatchNavigationAlertEngine` hiện có (3 dòng tiếng Việt thuần cho Redmi Watch 5 Active).

**Dừng lại chờ bạn phê duyệt:**
1. Bạn có muốn **tự host Valhalla** (VPS / máy chủ cá nhân / LAN) để làm **Sprint 1.7 POC** không?
2. Hay trước mắt chỉ làm **`R-01`** (`RoutingProvider` abstraction sẵn sàng) để không phụ thuộc server ngoài?

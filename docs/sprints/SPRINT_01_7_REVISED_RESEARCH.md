# Sprint 1.7 — Revised Motorcycle Routing Research

> **Trạng thái:** Đã hiệu chỉnh các giả định chưa kiểm chứng từ bản báo cáo đầu. **Chưa tích hợp vào app chính.**
> **Valhalla version được pin cho PoC:** `ghcr.io/gis-ops/docker-valhalla/valhalla:3.5.1`
> **Nguồn tài liệu:** `valhalla.github.io/valhalla/api/route/api-reference/`, `github.com/valhalla/valhalla`

---

## 1. Đính chính các giả định từ báo cáo trước

1. **Hỗ trợ tiếng Việt (`vi-VN`):**
   - Trong báo cáo trước có ghi giả định Valhalla hỗ trợ `vi-VN` native. Theo chỉ dẫn hiện tại, **không phụ thuộc vào câu hướng dẫn (narrative) tiếng Việt hay tiếng Anh của Valhalla**.
   - **Kiến trúc chuẩn đã chốt:** dùng **structured numeric `maneuver.type`** (0–43) kết hợp với **`street_names` thô từ OpenStreetMap** → chuyển qua **`VietnameseManeuverFormatter`** tự viết trong app (không dùng translation API, xuất đúng **3 dòng tiếng Việt thuần, không emoji** cho Redmi Watch 5 Active).
2. **`motor_scooter` vs. `motorcycle`:**
   - **Không** mặc định `motor_scooter` là profile tốt nhất cho Việt Nam.
   - Theo tài liệu Valhalla, `motor_scooter` có **`top_speed` mặc định là `45 km/h`** (thiên về xe moped/phân khối nhỏ) — trong khi xe máy phổ thông 110–160cc tại Việt Nam khác biệt đáng kể về tốc độ quốc lộ và giới hạn đường.
   - Cần benchmark đủ 4 profile trên cùng bộ 30 test cases: `motor_scooter_default`, `motor_scooter_tuned` (`top_speed: 60`, `use_highways: 0.0`), `motorcycle_default`, `motorcycle_tuned` (`use_highways: 0.0`).
3. **Hard vs. Soft Constraints:**
   - Giảm `use_highways = 0.0` chỉ là **soft penalty**, **không** đồng nghĩa với cấm tuyệt đối đi vào cao tốc (`highway=motorway`).
   - Phải kiểm tra thực tế trên graph Việt Nam các tag: `highway=motorway`, `highway=motorway_link`, `motorcycle=no`/`yes`, `motor_vehicle=no`, `motor_scooter`, `moped`, `mofa`, `access`, `access:conditional`, `motorcycle:conditional`, `oneway`, turn restrictions, private access, và barriers.
   - **Tuyệt đối không** fallback âm thầm sang tuyến đường ô tô khi motorcycle routing thất bại.
4. **Phần cứng VPS:**
   - **Không** mặc định VPS 2 GB RAM đủ để vừa build graph vừa serve production. Phải tách riêng bước **graph build** (trên máy build có >= 4 GB RAM) và bước **routing serve**.

---

## 2. Licensing & Deployment
- **Valhalla:** MIT License.
- **OpenStreetMap:** ODbL (phải ghi công `© OpenStreetMap contributors` trong app/UI; nếu phân phối lại graph/dữ liệu phái sinh phải tuân thủ Share-Alike theo ODbL).
- **Apple MapKit:** Cho phép vẽ overlay/polyline từ nguồn bên thứ ba (như Valhalla/OSM) lên nền Apple Maps.
- **Không** dùng public demo server (`valhalla1.openstreetmap.de`) làm dependency production.
- Khi triển khai server từ xa: bắt buộc HTTPS, authentication, rate limiting và không lưu trữ tọa độ người dùng lâu dài.

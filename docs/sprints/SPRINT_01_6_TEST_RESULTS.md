# Sprint 1.6 — Test Results & Checklist

> **Môi trường:** Windows (không có Xcode / iPhone thật tại chỗ). Build & compile verification được thực hiện trên GitHub Actions (`macos-latest`).

## Trạng thái
- **Static & Architecture Review:** PASS
- **Xcode Build Verification:** Chờ GitHub Actions `Build IPA` cho commit mới.
- **Physical iPhone 11 Testing:** PENDING (cần kiểm thử thực địa sau khi cài IPA).

## Checklist kiểm thử trên iPhone 11 thật (`414 × 896 pt`)
- [ ] Google Maps short URL (`maps.app.goo.gl/...`)
- [ ] Google Maps full place URL có `!3d<lat>!4d<lng>` và `@<lat>,<lng>` khác nhau (xác nhận dùng `!3d!4d`, không dùng `@`)
- [ ] Dropped pin (`?q=10.762622,106.660172`)
- [ ] Địa điểm không tồn tại trên Apple Maps (mở Custom POI với nhãn `"Từ Google Maps"`)
- [ ] Địa chỉ tiếng Việt & hẻm nhiều cấp
- [ ] Directions URL (`origin` + `destination`) → mở `RoutePreviewSheet`
- [ ] Directions URL có `travelmode=two_wheeler` / `bicycling` → hiện thông báo giới hạn MapKit
- [ ] Directions URL có `waypoints` → hiện thông báo MapKit chỉ tính 1 origin → 1 destination
- [ ] URL không hợp lệ / không phải Google Maps → hiện lỗi rõ ràng
- [ ] Import khi đang `Active Navigation` → hiện alert xác nhận trước khi đổi điểm đến
- [ ] Không gửi thông báo lên Redmi Watch 5 Active chỉ vì vừa import

# Sprint 1.7 — Vietnam Routing Benchmark Results

> **Trạng thái:** Bộ **30 test cases** đã sẵn sàng tại `poc/valhalla/scripts/benchmark_30_cases.py`.
> **Chưa chạy thực tế** do máy hiện tại chưa cài Docker (`PENDING_LOCAL_DOCKER`).

## 1. Phân nhóm 30 test cases (`VN-01` → `VN-30`)
- Đường nội thành TP.HCM: `VN-01`–`VN-03`
- Đường một chiều: `VN-04`–`VN-05`
- Hẻm nhỏ & hẻm thông nhau: `VN-06`–`VN-09`
- Cao tốc & đường dẫn cao tốc cấm xe máy: `VN-10`–`VN-13`
- Cầu / hầm / đường hạn chế xe máy: `VN-14`–`VN-15`
- Vòng xoay & quay đầu: `VN-16`–`VN-20`
- Quốc lộ: `VN-21`–`VN-22`
- Đường nông thôn Đồng Tháp: `VN-23`–`VN-25`
- Tuyến liên tỉnh: `VN-26`–`VN-28`
- Điểm đến Plus Code (`7P27GRCF+MJV`, `7P27GR9H+G7`): `VN-29`–`VN-30`

## 2. Bảng tổng hợp kết quả (4 costing profiles)

| Metric | `motor_scooter_default` | `motor_scooter_tuned` | `motorcycle_default` | `motorcycle_tuned` |
|---|---|---|---|---|
| Route success rate | `PENDING` | `PENDING` | `PENDING` | `PENDING` |
| Illegal road usage rate | `PENDING` | `PENDING` | `PENDING` | `PENDING` |
| Known restriction violations | `PENDING` | `PENDING` | `PENDING` | `PENDING` |
| Latency P50 / P95 / P99 (ms) | `PENDING` | `PENDING` | `PENDING` | `PENDING` |
| Alternative routes available | `PENDING` | `PENDING` | `PENDING` | `PENDING` |
| Street name accuracy | `PENDING` | `PENDING` | `PENDING` | `PENDING` |
| ETA accuracy (vs. real GPS logs) | `NOT_MEASURED` | `NOT_MEASURED` | `NOT_MEASURED` | `NOT_MEASURED` |

## 3. Acceptance Gate (chỉ đánh giá sau khi chạy PoC thật)
- [ ] Không có vi phạm đã biết trên bộ test đường cấm xe máy (`VN-10`–`VN-15`).
- [ ] Không đi vào cao tốc cấm xe máy trong bộ test.
- [ ] Không tạo maneuver hoặc tên đường giả.
- [ ] Không âm thầm fallback sang automobile routing.
- [ ] Ghi nhận rõ các tag OSM Việt Nam còn thiếu để quyết định hard restriction & chi phí hạ tầng.

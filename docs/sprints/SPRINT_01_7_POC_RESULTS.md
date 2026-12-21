# Sprint 1.7 — Valhalla Local PoC Results

> **Môi trường hiện tại:** Windows — **Docker chưa được cài đặt** (`docker: command not found`).
> Vì vậy PoC reproducible đã được tạo đầy đủ tại `poc/valhalla/`, nhưng **các số liệu chạy thật được đánh dấu `PENDING_LOCAL_DOCKER`** (không tạo số liệu giả).

## 1. Cấu trúc PoC đã tạo (`poc/valhalla/`)
- `docker-compose.yml` (pin `ghcr.io/gis-ops/docker-valhalla/valhalla:3.5.1`, bind `127.0.0.1:8002`)
- `scripts/download-vietnam.ps1` (tải `vietnam-latest.osm.pbf` từ Geofabrik + SHA-256)
- `scripts/health-check.ps1` (kiểm tra `/status`)
- `scripts/benchmark_30_cases.py` (30 test cases Việt Nam × 4 costing profiles)
- `README.md` (hướng dẫn chạy tái lập)

## 2. Chỉ số cần đo khi chạy trên máy có Docker

| Chỉ số | Trạng thái / Giá trị thực đo |
|---|---|
| Dataset source | `https://download.geofabrik.de/asia/vietnam-latest.osm.pbf` |
| Dataset timestamp | `PENDING_LOCAL_DOCKER` |
| Actual download size | `PENDING_LOCAL_DOCKER` |
| Routing graph size | `PENDING_LOCAL_DOCKER` |
| Graph build time | `PENDING_LOCAL_DOCKER` |
| Peak build RAM | `PENDING_LOCAL_DOCKER` |
| Peak build disk usage | `PENDING_LOCAL_DOCKER` |
| Routing server idle RAM | `PENDING_LOCAL_DOCKER` |
| Routing server peak RAM | `PENDING_LOCAL_DOCKER` |

## 3. Các bước chạy tiếp theo
Cài **Docker Desktop**, sau đó chạy đúng 4 lệnh trong `poc/valhalla/README.md` và cập nhật bảng số liệu thực đo ở trên.

# Valhalla Local PoC (Vietnam Motorcycle Routing)

Reproducible local Proof of Concept for **Sprint 1.7**.
Not integrated into the iOS app yet. Do **not** depend on public demo endpoints in production.

## Prerequisites
- Docker Desktop installed and running (recommended: >= 4 GB RAM allocated for graph build).
- Python 3.10+ (for `benchmark_30_cases.py`).

## Steps
1. Download Vietnam OSM extract from Geofabrik:
   ```powershell
   powershell -ExecutionPolicy Bypass -File scripts/download-vietnam.ps1
   ```
2. Start Valhalla (pinned `ghcr.io/gis-ops/docker-valhalla/valhalla:3.5.1`):
   ```powershell
   docker compose up -d
   ```
3. Wait for graph build to complete and verify health check:
   ```powershell
   powershell -ExecutionPolicy Bypass -File scripts/health-check.ps1
   ```
4. Run the 30-case Vietnam benchmark across 4 costing profiles:
   ```powershell
   python scripts/benchmark_30_cases.py --url http://127.0.0.1:8002 --out results.json
   ```
5. Record actual dataset timestamp, download size, graph size, RAM usage (`docker stats`), and P50/P95/P99 latency into `docs/sprints/SPRINT_01_7_POC_RESULTS.md` and `docs/sprints/SPRINT_01_7_BENCHMARK_RESULTS.md`.

#!/usr/bin/env python3
"""
30-case Vietnam Motorcycle Routing Benchmark for local Valhalla PoC.
Compares:
  1. motor_scooter_default
  2. motor_scooter_tuned
  3. motorcycle_default
  4. motorcycle_tuned

Uses structured maneuver types and raw OSM street_names (does NOT rely on vi-VN narrative).
"""
import argparse
import json
import statistics
import time
import urllib.request

PROFILES = {
    "motor_scooter_default": {"costing": "motor_scooter", "costing_options": {}},
    "motor_scooter_tuned": {
        "costing": "motor_scooter",
        "costing_options": {
            "motor_scooter": {
                "top_speed": 60,
                "use_highways": 0.0,
                "use_primary": 0.7,
                "use_trails": 0.0,
            }
        },
    },
    "motorcycle_default": {"costing": "motorcycle", "costing_options": {}},
    "motorcycle_tuned": {
        "costing": "motorcycle",
        "costing_options": {
            "motorcycle": {
                "use_highways": 0.0,
                "use_trails": 0.0,
            }
        },
    },
}

# 30 realistic Vietnam test cases
TEST_CASES = [
    ("VN-01", "HCMC inner city", "UEH Co so B -> Ben Thanh", (10.7611, 106.6684), (10.7725, 106.6980)),
    ("VN-02", "HCMC inner city", "Bitexco -> Landmark 81", (10.7717, 106.7044), (10.7950, 106.7219)),
    ("VN-03", "HCMC inner city", "Tan Son Nhat -> District 1", (10.8185, 106.6588), (10.7769, 106.7009)),
    ("VN-04", "One-way street", "Pasteur -> Hai Ba Trung", (10.7810, 106.6952), (10.7881, 106.6968)),
    ("VN-05", "One-way street", "Le Loi -> Nguyen Hue", (10.7736, 106.6989), (10.7745, 106.7037)),
    ("VN-06", "Small alley", "Phu Nhuan alley -> Huynh Van Banh", (10.7918, 106.6788), (10.7903, 106.6746)),
    ("VN-07", "Small alley", "Binh Thanh alley -> Xo Viet Nghe Tinh", (10.8032, 106.7082), (10.8015, 106.7114)),
    ("VN-08", "Through alley", "Le Van Sy -> Hoang Van Thu", (10.7897, 106.6730), (10.7995, 106.6699)),
    ("VN-09", "Through alley", "Nguyen Dinh Chieu -> Dien Bien Phu", (10.7751, 106.6879), (10.7729, 106.6824)),
    ("VN-10", "Motorway forbidden", "HCMC -> Bien Hoa (avoid CT01)", (10.8020, 106.7478), (10.9574, 106.8427)),
    ("VN-11", "Motorway forbidden", "District 2 -> Long Thanh (avoid CT01)", (10.7872, 106.7498), (10.7931, 106.9535)),
    ("VN-12", "Motorway ramp", "Mai Chi Tho -> Thu Duc", (10.7854, 106.7485), (10.8495, 106.7717)),
    ("VN-13", "Motorway forbidden", "Binh Chanh -> Ben Luc (avoid CT01)", (10.6928, 106.5974), (10.6413, 106.4892)),
    ("VN-14", "Restricted tunnel/bridge", "Q1 -> Thu Thiem across river", (10.7709, 106.7042), (10.7728, 106.7186)),
    ("VN-15", "Restricted road", "Pham Van Dong -> Go Vap", (10.8226, 106.6941), (10.8386, 106.6653)),
    ("VN-16", "Roundabout", "Cong Truong Dan Chu loop", (10.7779, 106.6823), (10.7791, 106.6769)),
    ("VN-17", "Roundabout", "Lang Cha Ca roundabout", (10.8012, 106.6599), (10.8007, 106.6661)),
    ("VN-18", "Roundabout", "Nga sau Phu Dong", (10.7717, 106.6929), (10.7689, 106.6897)),
    ("VN-19", "U-turn", "Vo Van Kiet U-turn", (10.7580, 106.6852), (10.7588, 106.6856)),
    ("VN-20", "U-turn", "Nguyen Van Linh U-turn", (10.7316, 106.7064), (10.7322, 106.7070)),
    ("VN-21", "National highway", "QL1A An Suong -> Binh Tan", (10.8442, 106.6129), (10.7654, 106.6032)),
    ("VN-22", "National highway", "QLN2 Duc Hoa -> Thap Muoi", (10.8756, 106.4258), (10.5217, 105.8240)),
    ("VN-23", "Rural Dong Thap", "Thap Muoi -> Cao Lanh", (10.5217, 105.8240), (10.4592, 105.6329)),
    ("VN-24", "Rural Dong Thap", "Thap Muoi -> Tram Chim", (10.5217, 105.8240), (10.7155, 105.5540)),
    ("VN-25", "Rural Dong Thap", "Cao Lanh -> Sa Dec", (10.4592, 105.6329), (10.2909, 105.7564)),
    ("VN-26", "Inter-provincial", "HCMC -> My Tho", (10.7611, 106.6684), (10.3550, 106.3647)),
    ("VN-27", "Inter-provincial", "HCMC -> Can Tho", (10.7611, 106.6684), (10.0452, 105.7469)),
    ("VN-28", "Inter-provincial", "HCMC -> Vung Tau", (10.7725, 106.6980), (10.3460, 107.0843)),
    ("VN-29", "Plus Code dest", "HCMC -> 7P27GRCF+MJV", (10.7611, 106.6684), (10.521738, 105.824047)),
    ("VN-30", "Custom POI coord", "Thap Muoi -> 7P27GR9H+G7", (10.521738, 105.824047), (10.518812, 105.828187)),
]


def query_valhalla(base_url, origin, dest, profile_cfg):
    payload = {
        "locations": [
            {"lat": origin[0], "lon": origin[1]},
            {"lat": dest[0], "lon": dest[1]},
        ],
        "costing": profile_cfg["costing"],
        "costing_options": profile_cfg["costing_options"],
        "units": "kilometers",
        "alternates": 1,
    }
    req = urllib.request.Request(
        f"{base_url.rstrip('/')}/route",
        data=json.dumps(payload).encode("utf-8"),
        headers={"Content-Type": "application/json"},
        method="POST",
    )
    t0 = time.perf_counter()
    with urllib.request.urlopen(req, timeout=15) as resp:
        data = json.loads(resp.read().decode("utf-8"))
    latency_ms = (time.perf_counter() - t0) * 1000.0
    return data, latency_ms


def percentile(values, p):
    if not values:
        return None
    s = sorted(values)
    idx = min(len(s) - 1, max(0, int(round((p / 100.0) * (len(s) - 1)))))
    return round(s[idx], 2)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--url", default="http://127.0.0.1:8002")
    parser.add_argument("--out", default="results.json")
    args = parser.parse_args()

    summary = {}
    for pname, pcfg in PROFILES.items():
        latencies = []
        ok = 0
        cases_out = []
        for cid, cat, label, orig, dest in TEST_CASES:
            try:
                data, ms = query_valhalla(args.url, orig, dest, pcfg)
                trip = data["trip"]
                leg = trip["legs"][0]
                maneuvers = leg.get("maneuvers", [])
                latencies.append(ms)
                ok += 1
                cases_out.append({
                    "id": cid,
                    "category": cat,
                    "label": label,
                    "status": "OK",
                    "latency_ms": round(ms, 2),
                    "distance_km": trip["summary"]["length"],
                    "duration_sec": trip["summary"]["time"],
                    "maneuver_count": len(maneuvers),
                    "has_alternate": "alternates" in data and len(data["alternates"]) > 0,
                    "street_names": [m.get("street_names", []) for m in maneuvers if m.get("street_names")][:5],
                })
            except Exception as exc:
                cases_out.append({"id": cid, "category": cat, "label": label, "status": "ERR", "error": str(exc)})

        summary[pname] = {
            "success_rate": f"{ok}/{len(TEST_CASES)}",
            "latency_p50_ms": percentile(latencies, 50),
            "latency_p95_ms": percentile(latencies, 95),
            "latency_p99_ms": percentile(latencies, 99),
            "cases": cases_out,
        }
        print(f"{pname}: {ok}/{len(TEST_CASES)} P50={summary[pname]['latency_p50_ms']}ms P95={summary[pname]['latency_p95_ms']}ms")

    with open(args.out, "w", encoding="utf-8") as f:
        json.dump(summary, f, ensure_ascii=False, indent=2)
    print(f"Saved -> {args.out}")


if __name__ == "__main__":
    main()

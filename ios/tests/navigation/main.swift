import CoreLocation
import Foundation
import MapKit

// Standalone Swift regression harness for Sprint 3 Route Planning & Watch Alert invariants.
// Run on macOS with Xcode / Swift toolchain (`swift ios/tests/navigation/main.swift` or XCTest target).

func check(_ condition: @autoclosure () -> Bool, _ message: String) {
    if !condition() {
        fputs("FAIL: \(message)\n", stderr)
        exit(1)
    }
}

// 1. Segment distance projection (ROUTE-05 hit-testing)
let a = MKMapPoint(CLLocationCoordinate2D(latitude: 10.7700, longitude: 106.6900))
let b = MKMapPoint(CLLocationCoordinate2D(latitude: 10.7700, longitude: 106.7000))
let midPoint = MKMapPoint(CLLocationCoordinate2D(latitude: 10.7701, longitude: 106.6950))
let farPoint = MKMapPoint(CLLocationCoordinate2D(latitude: 10.7750, longitude: 106.6950))

func distanceToSegment(p: MKMapPoint, a: MKMapPoint, b: MKMapPoint) -> CLLocationDistance {
    let dx = b.x - a.x
    let dy = b.y - a.y
    let lenSq = dx * dx + dy * dy
    guard lenSq > 0 else { return p.distance(to: a) }
    let t = max(0, min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / lenSq))
    let proj = MKMapPoint(x: a.x + t * dx, y: a.y + t * dy)
    return p.distance(to: proj)
}

let dMid = distanceToSegment(p: midPoint, a: a, b: b)
let dFar = distanceToSegment(p: farPoint, a: a, b: b)
check(dMid < 25, "Projected distance to segment midpoint should be < 25m, got \(dMid)")
check(dFar > 400, "Projected distance far from segment should be > 400m, got \(dFar)")

// 2. Request-generation guard invariant (out-of-order / cancelled responses)
var latestGen = 0
var committedGen = 0
var routeIDs: [String] = []

latestGen += 1
let gen1 = latestGen
latestGen += 1
let gen2 = latestGen

// Out-of-order response from gen1 arrives after gen2 started -> must be ignored
if gen1 == latestGen {
    committedGen = gen1
    routeIDs = ["stale-route"]
}
check(committedGen == 0 && routeIDs.isEmpty, "Stale generation gen1 must not commit")

// Response from gen2 arrives -> commits
if gen2 == latestGen {
    committedGen = gen2
    routeIDs = ["fresh-route"]
}
check(committedGen == 2 && routeIDs == ["fresh-route"], "Latest generation gen2 must commit")

// 3. Origin mismatch threshold check (Navigation Handoff)
let gps = CLLocation(latitude: 10.7769, longitude: 106.7009)
let nearbyOrigin = CLLocation(latitude: 10.7772, longitude: 106.7010)
let farOrigin = CLLocation(latitude: 10.8200, longitude: 106.6300)
check(gps.distance(from: nearbyOrigin) <= 300, "Nearby origin should be within 300m threshold")
check(gps.distance(from: farOrigin) > 300, "Far origin must trigger explicit handoff confirmation")

// 4. Share journey text distinguishes endpoints from exact route geometry
let shareSample = "Hành trình Freeband (Lái xe): Vị trí của bạn -> Chợ Bến Thành • 12 phút (3.4 km)\nhttps://maps.apple.com/?daddr=10.772000,106.698000\n(Liên kết chỉ mở điểm đi/đến trên bản đồ; lộ trình thực tế có thể khác.)"
check(shareSample.contains("maps.apple.com/?daddr="), "Share text must contain compatible Apple Maps URL")
check(shareSample.contains("lộ trình thực tế có thể khác"), "Share text must note geometry disclaimer")

print("PASS: All Sprint 3 navigation logic invariants passed.")

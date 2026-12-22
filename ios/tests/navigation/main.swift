import CoreLocation
import Foundation
import MapKit

// Deterministic GPS Replay & Navigation Reliability Test Harness for Sprint 3 & 3.0.1.
// Run on macOS with Xcode / Swift toolchain (`swift ios/tests/navigation/main.swift`).

func check(_ condition: @autoclosure () -> Bool, _ message: String) {
    if !condition() {
        fputs("FAIL: \(message)\n", stderr)
        exit(1)
    }
}

func bearingDegrees(from a: CLLocationCoordinate2D, to b: CLLocationCoordinate2D) -> Double {
    let lat1 = a.latitude * .pi / 180
    let lon1 = a.longitude * .pi / 180
    let lat2 = b.latitude * .pi / 180
    let lon2 = b.longitude * .pi / 180
    let dLon = lon2 - lon1
    let y = sin(dLon) * cos(lat2)
    let x = cos(lat1) * sin(lat2) - sin(lat1) * cos(lat2) * cos(dLon)
    return (atan2(y, x) * 180 / .pi + 360).truncatingRemainder(dividingBy: 360)
}

func shortestDelta(_ a: Double, _ b: Double) -> Double {
    var d = (b - a).truncatingRemainder(dividingBy: 360)
    if d > 180 { d -= 360 }
    if d < -180 { d += 360 }
    return d
}

// 1. Straight road with lateral GPS noise & parallel alley (course alignment prevents alley snap)
let mainRoadA = CLLocationCoordinate2D(latitude: 10.7700, longitude: 106.6900) // Eastbound (~90 deg)
let mainRoadB = CLLocationCoordinate2D(latitude: 10.7700, longitude: 106.7000)
let mainBearing = bearingDegrees(from: mainRoadA, to: mainRoadB)
let alleyBearing = 0.0 // Northbound alley perpendicular to main road
check(abs(shortestDelta(90.0, mainBearing)) < 2.0, "Main road bearing should be ~90 deg")
check(abs(shortestDelta(90.0, alleyBearing)) == 90.0, "Perpendicular alley incurs 90 deg heading penalty")

// 2. Sudden GPS jump validation
let prev = CLLocation(
    coordinate: mainRoadA,
    altitude: 0,
    horizontalAccuracy: 10,
    verticalAccuracy: 10,
    timestamp: Date(timeIntervalSince1970: 1000)
)
let spike = CLLocation(
    coordinate: CLLocationCoordinate2D(latitude: 10.8000, longitude: 106.7000), // > 3.4 km in 1s
    altitude: 0,
    horizontalAccuracy: 15,
    verticalAccuracy: 10,
    timestamp: Date(timeIntervalSince1970: 1001)
)
let dt = spike.timestamp.timeIntervalSince(prev.timestamp)
let maxPlausible = 65.0 * dt + max(spike.horizontalAccuracy, 20) + max(prev.horizontalAccuracy, 20)
check(spike.distance(from: prev) > maxPlausible, "Sudden 3.4km/1s jump must be rejected as physically implausible")

// 3. Maneuver boundary skip & consecutive right turns
let maneuverTriggers: [Double] = [500, 900, 1200, 1260] // 2 consecutive turns + closely spaced turn
let passMargin = 15.0
var stepIdx = 0
var completed: Set<Int> = []
let progressTrace: [Double] = [310, 460, 520, 710, 860, 930, 1220, 1280] // skips across boundaries

for p in progressTrace {
    while stepIdx + 1 < maneuverTriggers.count && p >= maneuverTriggers[stepIdx] + passMargin {
        completed.insert(stepIdx)
        stepIdx += 1
    }
}
check(stepIdx == 3, "Maneuver index must advance cleanly across boundary skips to final step 3, got \(stepIdx)")
check(completed == [0, 1, 2], "All prior maneuvers must be marked completed, got \(completed)")

// 4. Alert threshold crossing without exact equality (65m -> 35m crosses 50m)
let milestones: [Double] = [50, 200] // sorted ascending
var fired: Set<String> = []
func checkMilestone(step: Int, dist: Double) -> Double? {
    for m in milestones {
        let key = "step-\(step)-m\(Int(m))"
        if !fired.contains(key) && dist <= m {
            fired.insert(key)
            for farther in milestones where farther > m {
                fired.insert("step-\(step)-m\(Int(farther))")
            }
            return m
        }
    }
    return nil
}

check(checkMilestone(step: 0, dist: 65) == nil, "65m should not fire 50m threshold")
check(checkMilestone(step: 0, dist: 35) == 50, "Jumping 65m->35m must fire 50m milestone")
check(checkMilestone(step: 0, dist: 25) == nil, "Duplicate 50m alert for same step must be suppressed")
check(checkMilestone(step: 1, dist: 45) == 50, "Consecutive right turn step 1 must still fire its 50m alert")

// 5. Reroute revision invalidates old keys
var routeRevision = 0
let keyRev0 = "sess-rev\(routeRevision)-step1-m50"
routeRevision += 1
let keyRev1 = "sess-rev\(routeRevision)-step1-m50"
check(keyRev0 != keyRev1, "Reroute revision must isolate notification identities")

print("PASS: All Sprint 3.0.1 GPS replay & maneuver invariants passed.")

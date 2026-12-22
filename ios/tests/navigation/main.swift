import CoreLocation
import Foundation
import MapKit

// Production Swift Automated Test Suite for Sprint 3.0.2.
// Compiled directly against:
// - ios/Freeband/UI/Navigation/RouteMapMatcher.swift
// - ios/Freeband/UI/Navigation/NavigationDiagnosticsLogger.swift
// - ios/Freeband/UI/Navigation/WatchNavigationAlertEngine.swift

var passedCount = 0

func check(_ condition: @autoclosure () -> Bool, _ message: String) {
    if !condition() {
        fputs("FAIL: \(message)\n", stderr)
        exit(1)
    }
    passedCount += 1
}

func makeLoc(
    lat: Double,
    lon: Double,
    acc: Double = 10,
    speed: Double = 10,
    course: Double = -1,
    courseAcc: Double = 10,
    ts: TimeInterval = 1000
) -> CLLocation {
    CLLocation(
        coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lon),
        altitude: 0,
        horizontalAccuracy: acc,
        verticalAccuracy: 10,
        course: course,
        courseAccuracy: courseAcc,
        speed: speed,
        speedAccuracy: 1,
        timestamp: Date(timeIntervalSince1970: ts)
    )
}

// 1. Straight road & parallel/perpendicular road matching (RouteGeometryIndex)
var mainCoords = [
    CLLocationCoordinate2D(latitude: 10.7700, longitude: 106.6900),
    CLLocationCoordinate2D(latitude: 10.7700, longitude: 106.6950),
    CLLocationCoordinate2D(latitude: 10.7700, longitude: 106.7000)
]
let mainPolyline = MKPolyline(coordinates: &mainCoords, count: mainCoords.count)
let mainIndex = RouteGeometryIndex(polyline: mainPolyline)
check(mainIndex.segments.count == 2, "RouteGeometryIndex must build 2 segments")
check(mainIndex.totalLengthMeters > 900, "Total route length must be > 900m")

// Lateral GPS noise (12m south of main road) with eastbound course (90 deg) -> HIGH confidence
let noisyEast = makeLoc(lat: 10.7699, lon: 106.6930, acc: 10, speed: 10, course: 90, courseAcc: 10, ts: 1001)
let m1 = mainIndex.match(location: noisyEast, previousDistanceAlongRoute: 200, elapsedSeconds: 10)
check(m1 != nil && m1!.confidence == .high, "Lateral 12m noise with aligned course must match HIGH")
check(abs(m1!.matchedCoordinate.latitude - 10.7700) < 0.00002, "Matched coordinate must project onto main road")

// Low-speed invalid course should NOT penalize valid segment
let slowWalk = makeLoc(lat: 10.77005, lon: 106.6940, acc: 10, speed: 0.4, course: 270, courseAcc: 10, ts: 1002)
let mSlow = mainIndex.match(location: slowWalk, previousDistanceAlongRoute: 300, elapsedSeconds: 5)
check(mSlow != nil && mSlow!.confidence != .low, "Low-speed invalid course must be ignored by heading penalty")

// 2. Route loop / U-turn continuity & backward recovery
var loopCoords = [
    CLLocationCoordinate2D(latitude: 10.7700, longitude: 106.6900),
    CLLocationCoordinate2D(latitude: 10.7700, longitude: 106.6950),
    CLLocationCoordinate2D(latitude: 10.7705, longitude: 106.6950),
    CLLocationCoordinate2D(latitude: 10.7705, longitude: 106.6900)
]
let loopPolyline = MKPolyline(coordinates: &loopCoords, count: loopCoords.count)
let loopIndex = RouteGeometryIndex(polyline: loopPolyline)
// Going eastbound at start of loop -> must match segment 0 (eastbound), not segment 2 (westbound return)
let eastAtLoop = makeLoc(lat: 10.7702, lon: 106.6920, acc: 15, speed: 10, course: 90, courseAcc: 10, ts: 1005)
let mLoop = loopIndex.match(location: eastAtLoop, previousDistanceAlongRoute: 180, elapsedSeconds: 3)
check(mLoop?.segmentIndex == 0, "Parallel U-turn return must not cause forward teleportation")

// 3. Intentional route deviation (> 75m cross-track) -> LOW confidence
let offRoute = makeLoc(lat: 10.7710, lon: 106.6930, acc: 10, speed: 10, course: 0, courseAcc: 10, ts: 1010)
let mOff = mainIndex.match(location: offRoute, previousDistanceAlongRoute: 300, elapsedSeconds: 5)
check(mOff?.confidence == .low && mOff!.crossTrackDistance > 90, "Intentional deviation must yield LOW confidence")

// 4. LocationJumpValidator: duplicate timestamp, sudden jump, GPS outage recovery
let baseLoc = makeLoc(lat: 10.7700, lon: 106.6900, acc: 10, ts: 1000)
let dupLoc = makeLoc(lat: 10.7700, lon: 106.6901, acc: 10, ts: 1000)
let jumpLoc = makeLoc(lat: 10.7900, lon: 106.7100, acc: 10, ts: 1001)
let recoveredLoc = makeLoc(lat: 10.7800, lon: 106.7000, acc: 15, ts: 1025)
check(!LocationJumpValidator.isPlausible(candidate: dupLoc, previous: baseLoc), "Duplicate timestamp must be rejected")
check(!LocationJumpValidator.isPlausible(candidate: jumpLoc, previous: baseLoc, maxSpeedMetersPerSecond: 65), "Sudden jump must be rejected")
check(LocationJumpValidator.isPlausible(candidate: recoveredLoc, previous: baseLoc, maxSpeedMetersPerSecond: 65), "Recovery after >15s outage must succeed")

// 5. WatchNavigationAlertEngine & WatchNotificationFormatter (MainActor)
MainActor.assumeIsolated {
    let engine = WatchNavigationAlertEngine()
    engine.estimatedLatencySeconds = 0
    engine.verbosity = .standard // [200, 50]
    engine.startNewSession()

    // First sample already inside 50m -> triggers near alert (50m) and consumes 200m
    let r1 = engine.evaluateTurn(stepIndex: 1, rawInstruction: "Turn right onto Huỳnh Văn Bánh", distanceMeters: 45, speedMetersPerSecond: 8)
    check(r1.candidate != nil && r1.candidate!.milestoneMeters == 50, "Sample inside 50m must trigger near milestone")
    check(r1.candidate!.message.body.contains("➡️ Rẽ phải"), "Verified arrow emoji must be preserved")
    check(r1.candidate!.message.body.contains("Huỳnh Văn Bánh"), "Street name must be preserved")

    // Before confirmDispatched (e.g. BLE_BUSY), same milestone remains eligible
    let rRetry = engine.evaluateTurn(stepIndex: 1, rawInstruction: "Turn right onto Huỳnh Văn Bánh", distanceMeters: 42, speedMetersPerSecond: 8)
    check(rRetry.candidate != nil, "Unconfirmed BLE_BUSY alert must remain eligible")

    engine.confirmDispatched(rRetry.candidate!)
    let rDup = engine.evaluateTurn(stepIndex: 1, rawInstruction: "Turn right onto Huỳnh Văn Bánh", distanceMeters: 38, speedMetersPerSecond: 8)
    check(rDup.candidate == nil, "Dispatched alert must be deduplicated")

    // Consecutive identical right turn (stepIndex 2) must still be eligible
    let r2 = engine.evaluateTurn(stepIndex: 2, rawInstruction: "Turn right onto Lê Văn Sỹ", distanceMeters: 48, speedMetersPerSecond: 8)
    check(r2.candidate != nil && r2.candidate!.stepIndex == 2, "Consecutive right turn must remain eligible")

    // Completed maneuver must be suppressed
    engine.markManeuverCompleted(stepIndex: 2)
    let rDone = engine.evaluateTurn(stepIndex: 2, rawInstruction: "Turn right onto Lê Văn Sỹ", distanceMeters: 20, speedMetersPerSecond: 8)
    check(rDone.suppressedReason == .maneuverCompleted, "Completed maneuver must return MANEUVER_COMPLETED")

    // Reroute increments revision ID
    let prevRev = engine.routeRevisionID
    engine.resetForReroute()
    check(engine.routeRevisionID == prevRev + 1, "Reroute must increment routeRevisionID")

    // Diagnostics logger separates critical events from sampled MATCH logs
    let logger = NavigationDiagnosticsLogger()
    logger.isEnabled = true
    logger.clear()
    logger.record("STEP_ADVANCE", "step=1")
    logger.record("MATCH", "sample1", forceSample: true)
    check(logger.criticalEvents.count == 1 && logger.gpsSamples.count == 1, "Diagnostics must separate critical and GPS sample buffers")
}

print("PASS: \(passedCount) production Swift navigation assertions passed.")

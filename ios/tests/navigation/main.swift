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
    UserDefaults.standard.removeObject(forKey: NavigationArrowStyle.storageKey)
    let engine = WatchNavigationAlertEngine()
    engine.estimatedLatencySeconds = 0
    engine.verbosity = .standard // [200, 50]
    engine.startNewSession()

    // First sample already inside 50m -> triggers near alert (50m) and consumes 200m
    let r1 = engine.evaluateTurn(stepIndex: 1, rawInstruction: "Turn right onto Huỳnh Văn Bánh", distanceMeters: 45, speedMetersPerSecond: 8)
    check(r1.candidate != nil && r1.candidate!.milestoneMeters == 50, "Sample inside 50m must trigger near milestone")
    check(r1.candidate!.message.body.contains("→ Rẽ phải"), "Default Unicode right arrow must be preserved")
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

    // 6. Arrow style registry, Unicode code points, UTF-8 truncation, and test isolation
    for style in NavigationArrowStyle.allCases {
        for maneuver in NavigationManeuverKind.allCases {
            let msg = WatchNotificationFormatter.formatPreviewOrTest(distanceMeters: 50, maneuver: maneuver, style: style)
            check(msg.title == "50m", "Line 1 distance must be 50m for \(style)/\(maneuver)")
            let lines = msg.body.components(separatedBy: "\n")
            check(lines.count == 2, "Body must contain action line + street line for \(style)/\(maneuver)")
            check(lines[0].contains(maneuver.vietnameseInstruction), "Vietnamese instruction must be preserved")
            let sym = NavigationArrowRegistry.symbol(for: maneuver, style: style)
            if style == .textOnly {
                check(sym.isEmpty && lines[0] == maneuver.vietnameseInstruction, "TextOnly must omit arrow symbol")
            } else {
                check(!sym.isEmpty && lines[0].hasPrefix(sym + " "), "Arrow symbol must prefix action line")
            }
        }
    }

    check(NavigationArrowRegistry.codePoints(of: "\u{27A1}\u{FE0F}") == "U+27A1 U+FE0F", "Emoji right arrow must preserve VS16")
    check(NavigationArrowRegistry.codePoints(of: "\u{27A1}") == "U+27A1", "Text right arrow must not gain VS16")
    check(NavigationArrowRegistry.codePoints(of: "\u{2192}") == "U+2192", "Unicode right arrow code point must match")
    check(NavigationArrowRegistry.codePoints(of: "\u{279C}") == "U+279C", "Decorative right arrow code point must match")

    // Unknown maneuver fallback must not invent a direction
    let unknownMsg = WatchNotificationFormatter.formatTurn(key: "unk", distanceMeters: 80, rawInstruction: "Follow route", style: .unicode)
    check(unknownMsg.body == "Follow route", "Unknown maneuver must use neutral text fallback without invented arrow")

    // UTF-8 grapheme-safe truncation must preserve valid UTF-8 and never split variation selectors or diacritics
    let longStreet = "Đường Nguyễn Thị Minh Khai nối dài Phường Bến Nghé Quận 1 Thành phố Hồ Chí Minh"
    let truncated = NavigationArrowRegistry.truncateUTF8PreservingGraphemes(longStreet, maxUTF8Bytes: 32)
    check(truncated.utf8.count <= 32, "Truncated string must fit within maxUTF8Bytes")
    check(String(data: Data(truncated.utf8), encoding: .utf8) == truncated, "Truncated UTF-8 must remain valid")

    // Settings persistence round-trip (default is .unicode per Sprint 3.0.3.1)
    UserDefaults.standard.set(NavigationArrowStyle.decorative.rawValue, forKey: NavigationArrowStyle.storageKey)
    check(WatchNotificationFormatter.currentArrowStyle == .decorative, "Arrow style must persist via UserDefaults")
    UserDefaults.standard.removeObject(forKey: NavigationArrowStyle.storageKey)
    check(WatchNotificationFormatter.currentArrowStyle == .unicode, "Default arrow style must be .unicode")

    // Test formatting must not mutate WatchNavigationAlertEngine production state
    let prevStepState = engine.state(for: 0)
    _ = WatchNotificationFormatter.formatPreviewOrTest(maneuver: .right, style: .decorative)
    check(engine.state(for: 0) == prevStepState, "Preview/test formatting must not touch production alert state")

    // 7. Sprint 3.0.3 Rerouting episode isolation, reacquisition, and post-reroute maneuver resumption
    engine.startNewSession()
    _ = engine.evaluateTurn(stepIndex: 1, rawInstruction: "Turn left onto Võ Văn Tần", distanceMeters: 40, speedMetersPerSecond: 9)
    let firstTurn = engine.evaluateTurn(stepIndex: 1, rawInstruction: "Turn left onto Võ Văn Tần", distanceMeters: 40, speedMetersPerSecond: 9)
    check(firstTurn.candidate != nil, "Pre-reroute turn candidate must be generated")
    engine.confirmDispatched(firstTurn.candidate!)

    // Simulate reroute commit: revision increments, old step states cleared, new route index reacquires moving GPS
    let oldRev = engine.routeRevisionID
    engine.resetForReroute()
    check(engine.routeRevisionID == oldRev + 1, "Reroute must increment routeRevisionID")
    check(engine.state(for: 1) == .pending, "Post-reroute maneuver state must reset to .pending")

    var newRouteCoords = [
        CLLocationCoordinate2D(latitude: 10.7720, longitude: 106.6900),
        CLLocationCoordinate2D(latitude: 10.7720, longitude: 106.6960)
    ]
    let newIndex = RouteGeometryIndex(polyline: MKPolyline(coordinates: &newRouteCoords, count: newRouteCoords.count))
    let movingGPS = makeLoc(lat: 10.7720, lon: 106.6915, acc: 10, speed: 10, course: 90, courseAcc: 10, ts: 2005)
    let reacquired = newIndex.match(location: movingGPS, previousDistanceAlongRoute: nil, elapsedSeconds: nil)
    check(reacquired != nil && reacquired!.distanceAlongRoute > 100 && reacquired!.confidence == .high,
          "Post-reroute reacquisition must initialize progress > 0 at current GPS position")

    // First maneuver on replacement route must fire cleanly
    let postRerouteTurn = engine.evaluateTurn(stepIndex: 1, rawInstruction: "Turn right onto Cách Mạng Tháng 8", distanceMeters: 45, speedMetersPerSecond: 10)
    check(postRerouteTurn.candidate != nil && postRerouteTurn.candidate!.routeRevisionID == oldRev + 1,
          "First maneuver on new route revision must fire cleanly")

    // Stale candidate from old revision must not confirm on new revision
    engine.confirmDispatched(firstTurn.candidate!)
    check(engine.state(for: 1) == .pending, "Stale candidate from old revision must not mutate new revision state")

    // 8. Sprint 3.0.3.1 Unicode code points, roundabout entry/exit, U-turn, and start/arrival events
    let expectedUnicode: [(NavigationManeuverKind, String)] = [
        (.straight, "U+2191"),
        (.left, "U+2190"),
        (.right, "U+2192"),
        (.slightLeft, "U+2196"),
        (.slightRight, "U+2197"),
        (.uTurnLeft, "U+21B6"),
        (.uTurnRight, "U+21B7"),
        (.roundabout, "U+27F3"),
        (.roundaboutExit, "U+2197"),
        (.navigationStarted, "U+25B6"),
        (.arrival, "U+25CE")
    ]
    for (kind, expectedCP) in expectedUnicode {
        let sym = NavigationArrowRegistry.symbol(for: kind, style: .unicode)
        check(NavigationArrowRegistry.codePoints(of: sym) == expectedCP, "Unicode code point mismatch for \(kind)")
    }

    let rbEntry = WatchNotificationFormatter.formatTurn(key: "rb1", distanceMeters: 150, rawInstruction: "Enter roundabout", style: .unicode)
    check(rbEntry.body == "⟳ Vào vòng xoay", "Roundabout entry must format with ⟳")
    let rbExit = WatchNotificationFormatter.formatTurn(key: "rb2", distanceMeters: 50, rawInstruction: "Take the 2nd exit at the roundabout onto Lê Lợi", style: .unicode)
    check(rbExit.body == "↗ Ra lối ra số 2\nLê Lợi", "Roundabout exit must extract exit number and use ↗")
    let uLeft = WatchNotificationFormatter.formatTurn(key: "ul", distanceMeters: 80, rawInstruction: "Make a U-turn left onto Nguyễn Tri Phương", style: .unicode)
    check(uLeft.body == "↶ Quay đầu trái\nNguyễn Tri Phương", "U-turn left must use ↶")
    let uRight = WatchNotificationFormatter.formatTurn(key: "ur", distanceMeters: 80, rawInstruction: "Quay đầu phải vào Hai Bà Trưng", style: .unicode)
    check(uRight.body == "↷ Quay đầu phải\nHai Bà Trưng", "U-turn right must use ↷")
    let startPreview = WatchNotificationFormatter.formatPreviewOrTest(maneuver: .navigationStarted, style: .unicode)
    check(startPreview.body.hasPrefix("▶ Bắt đầu điều hướng"), "Start event must use ▶")
    let arrPreview = WatchNotificationFormatter.formatPreviewOrTest(maneuver: .arrival, style: .unicode)
    check(arrPreview.body.hasPrefix("◎ Đến nơi"), "Arrival event must use ◎")

    // 9. Hybrid per-maneuver overrides, candidate matrix, and UserDefaults persistence
    let hybridOverrides: [String: ManeuverGlyphConfiguration] = [
        NavigationManeuverKind.uTurnLeft.rawValue: ManeuverGlyphConfiguration(mode: .customSymbol, customSymbol: "🔙"),
        NavigationManeuverKind.roundabout.rawValue: ManeuverGlyphConfiguration(mode: .customSymbol, customSymbol: "🔄"),
        NavigationManeuverKind.uTurnRight.rawValue: ManeuverGlyphConfiguration(mode: .textOnly, customSymbol: nil),
        NavigationManeuverKind.navigationStarted.rawValue: ManeuverGlyphConfiguration(mode: .customSymbol, customSymbol: "▶️")
    ]
    NavigationArrowRegistry.saveOverrides(hybridOverrides)
    let loadedOverrides = NavigationArrowRegistry.loadOverrides()
    check(loadedOverrides == hybridOverrides, "Hybrid overrides must persist round-trip in UserDefaults")

    // Normal maneuvers keep Unicode; overridden maneuvers use their override
    check(NavigationArrowRegistry.resolvedSymbol(for: .right, globalStyle: .unicode, overrides: loadedOverrides) == "→", "Unmodified right turn must retain Unicode →")
    let uTurnHybrid = WatchNotificationFormatter.formatTurn(key: "hyb1", distanceMeters: 80, rawInstruction: "U-turn left onto Nguyễn Tri Phương", style: .unicode)
    check(uTurnHybrid.body == "🔙 Quay đầu trái\nNguyễn Tri Phương", "U-turn left override must take precedence over global style")
    let uRightTextOnly = WatchNotificationFormatter.formatTurn(key: "hyb2", distanceMeters: 80, rawInstruction: "U-turn right onto Hai Bà Trưng", style: .unicode)
    check(uRightTextOnly.body == "Quay đầu phải\nHai Bà Trưng", "Text-only per-maneuver override must omit arrow symbol")
    check(NavigationArrowRegistry.codePoints(of: "▶️") == "U+25B6 U+FE0F", "Play button emoji must preserve VS16")
    check(NavigationArrowRegistry.codePoints(of: "🔙") == "U+1F519", "BACK arrow emoji code point must match")
    check(NavigationArrowRegistry.codePoints(of: "🔄") == "U+1F504", "Counterclockwise arrows code point must match")
    check(NavigationArrowRegistry.codePoints(of: "🔃") == "U+1F503", "Clockwise vertical arrows code point must match")

    // Clean up test overrides
    UserDefaults.standard.removeObject(forKey: NavigationArrowRegistry.overridesStorageKey)
}

print("PASS: \(passedCount) production Swift navigation assertions passed.")

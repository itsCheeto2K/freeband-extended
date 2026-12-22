import CoreLocation
import Foundation
import MapKit

/// Confidence level of route-constrained map matching.
enum RouteMatchConfidence: String, Codable, Equatable {
    case high
    case medium
    case low
}

/// Output of projecting a validated GPS sample onto the active `MKRoute` polyline.
struct RouteMatchResult: Equatable {
    let matchedCoordinate: CLLocationCoordinate2D
    let distanceAlongRoute: CLLocationDistance
    let crossTrackDistance: CLLocationDistance
    let segmentIndex: Int
    let segmentBearing: CLLocationDirection
    let confidence: RouteMatchConfidence
    let scoreMarginToSecondBest: Double

    static func == (lhs: RouteMatchResult, rhs: RouteMatchResult) -> Bool {
        lhs.segmentIndex == rhs.segmentIndex &&
        lhs.confidence == rhs.confidence &&
        abs(lhs.distanceAlongRoute - rhs.distanceAlongRoute) < 0.1 &&
        abs(lhs.crossTrackDistance - rhs.crossTrackDistance) < 0.1
    }
}

/// Precomputed polyline segment geometry for fast, deterministic route-constrained map matching.
struct RouteGeometryIndex {
    struct Segment {
        let index: Int
        let startPoint: MKMapPoint
        let endPoint: MKMapPoint
        let startCoordinate: CLLocationCoordinate2D
        let endCoordinate: CLLocationCoordinate2D
        let lengthMeters: CLLocationDistance
        let cumulativeStartMeters: CLLocationDistance
        let bearingDegrees: CLLocationDirection
    }

    let segments: [Segment]
    let totalLengthMeters: CLLocationDistance

    init(polyline: MKPolyline) {
        let count = polyline.pointCount
        guard count >= 2 else {
            self.segments = []
            self.totalLengthMeters = 0
            return
        }
        let pts = polyline.points()
        var built: [Segment] = []
        built.reserveCapacity(count - 1)
        var cumulative: CLLocationDistance = 0

        for i in 0..<(count - 1) {
            let a = pts[i]
            let b = pts[i + 1]
            let cA = a.coordinate
            let cB = b.coordinate
            let len = CLLocation(latitude: cA.latitude, longitude: cA.longitude)
                .distance(from: CLLocation(latitude: cB.latitude, longitude: cB.longitude))
            guard len > 0.2 else { continue }
            let bearing = Self.bearing(from: cA, to: cB)
            built.append(
                Segment(
                    index: built.count,
                    startPoint: a,
                    endPoint: b,
                    startCoordinate: cA,
                    endCoordinate: cB,
                    lengthMeters: len,
                    cumulativeStartMeters: cumulative,
                    bearingDegrees: bearing
                )
            )
            cumulative += len
        }
        self.segments = built
        self.totalLengthMeters = cumulative
    }

    /// Evaluates candidate segments using cross-track distance, horizontal accuracy, GPS course alignment,
    /// and monotonic progress continuity relative to the previous match.
    func match(
        location: CLLocation,
        previousDistanceAlongRoute: CLLocationDistance?,
        elapsedSeconds: TimeInterval?
    ) -> RouteMatchResult? {
        guard !segments.isEmpty,
              CLLocationCoordinate2DIsValid(location.coordinate),
              location.horizontalAccuracy >= 0 else {
            return nil
        }

        let userPoint = MKMapPoint(location.coordinate)
        let accuracyScale = max(location.horizontalAccuracy, 15.0)
        let hasValidCourse = location.course >= 0 &&
            location.courseAccuracy >= 0 &&
            location.courseAccuracy <= 45 &&
            location.speed >= 1.5

        let expectedMaxForward: CLLocationDistance
        if let dt = elapsedSeconds, dt > 0 {
            let speedUpper = max(location.speed, 12.0) * 1.5
            expectedMaxForward = speedUpper * dt + accuracyScale + 35
        } else {
            expectedMaxForward = totalLengthMeters
        }

        var bestScore = Double.greatestFiniteMagnitude
        var secondBestDistinctScore = Double.greatestFiniteMagnitude
        var bestCandidate: (coord: CLLocationCoordinate2D, along: CLLocationDistance, crossTrack: CLLocationDistance, segIndex: Int, bearing: CLLocationDirection)?

        for seg in segments {
            let dx = seg.endPoint.x - seg.startPoint.x
            let dy = seg.endPoint.y - seg.startPoint.y
            let lenSq = dx * dx + dy * dy
            let t: Double = lenSq > 0
                ? max(0.0, min(1.0, ((userPoint.x - seg.startPoint.x) * dx + (userPoint.y - seg.startPoint.y) * dy) / lenSq))
                : 0.0

            let projCoord = CLLocationCoordinate2D(
                latitude: seg.startCoordinate.latitude + t * (seg.endCoordinate.latitude - seg.startCoordinate.latitude),
                longitude: seg.startCoordinate.longitude + t * (seg.endCoordinate.longitude - seg.startCoordinate.longitude)
            )
            let crossTrack = location.distance(from: CLLocation(latitude: projCoord.latitude, longitude: projCoord.longitude))
            let along = seg.cumulativeStartMeters + t * seg.lengthMeters

            // 1. Normalized lateral distance cost
            var score = crossTrack / accuracyScale

            // 2. Heading alignment penalty (distinguishes parallel/perpendicular alleys & opposite lanes)
            if hasValidCourse {
                let angleDiff = abs(Self.shortestAngleDelta(from: location.course, to: seg.bearingDegrees))
                if angleDiff > 110 {
                    score += 3.5
                } else if angleDiff > 55 {
                    score += 1.6
                } else {
                    score += (angleDiff / 90.0) * 0.4
                }
            }

            // 3. Monotonic continuity penalty (soft enough to allow legitimate turnaround recovery)
            if let prevAlong = previousDistanceAlongRoute {
                let delta = along - prevAlong
                if delta < -25 {
                    score += 2.5 + min(abs(delta) / 60.0, 4.0)
                } else if delta > expectedMaxForward {
                    score += 2.0 + min((delta - expectedMaxForward) / 80.0, 4.0)
                }
            }

            if score < bestScore {
                if let prevBest = bestCandidate, abs(along - prevBest.along) > 35 {
                    secondBestDistinctScore = min(secondBestDistinctScore, bestScore)
                }
                bestScore = score
                bestCandidate = (projCoord, along, crossTrack, seg.index, seg.bearingDegrees)
            } else if let best = bestCandidate, abs(along - best.along) > 35, score < secondBestDistinctScore {
                secondBestDistinctScore = score
            }
        }

        guard let best = bestCandidate else { return nil }
        let margin = secondBestDistinctScore.isFinite ? (secondBestDistinctScore - bestScore) : 10.0
        let headingBad = hasValidCourse && abs(Self.shortestAngleDelta(from: location.course, to: best.bearing)) > 75
        let isAmbiguous = margin < 0.35

        let confidence: RouteMatchConfidence
        if best.crossTrack <= max(28.0, location.horizontalAccuracy * 1.1) && !headingBad && !isAmbiguous {
            confidence = .high
        } else if best.crossTrack <= max(50.0, location.horizontalAccuracy * 1.5) && !headingBad {
            confidence = (isAmbiguous && !hasValidCourse) ? .low : .medium
        } else {
            confidence = .low
        }

        return RouteMatchResult(
            matchedCoordinate: best.coord,
            distanceAlongRoute: best.along,
            crossTrackDistance: best.crossTrack,
            segmentIndex: best.segIndex,
            segmentBearing: best.bearing,
            confidence: confidence,
            scoreMarginToSecondBest: margin
        )
    }

    static func bearing(from a: CLLocationCoordinate2D, to b: CLLocationCoordinate2D) -> CLLocationDirection {
        let lat1 = a.latitude * .pi / 180
        let lon1 = a.longitude * .pi / 180
        let lat2 = b.latitude * .pi / 180
        let lon2 = b.longitude * .pi / 180
        let dLon = lon2 - lon1
        let y = sin(dLon) * cos(lat2)
        let x = cos(lat1) * sin(lat2) - sin(lat1) * cos(lat2) * cos(dLon)
        let deg = atan2(y, x) * 180 / .pi
        return (deg + 360).truncatingRemainder(dividingBy: 360)
    }

    static func shortestAngleDelta(from a: Double, to b: Double) -> Double {
        var delta = (b - a).truncatingRemainder(dividingBy: 360)
        if delta > 180 { delta -= 360 }
        if delta < -180 { delta += 360 }
        return delta
    }
}

/// Evaluates whether a raw GPS sample is physically plausible given the last accepted sample.
enum LocationJumpValidator {
    static func isPlausible(
        candidate: CLLocation,
        previous: CLLocation?,
        maxSpeedMetersPerSecond: CLLocationSpeed = 65.0
    ) -> Bool {
        guard CLLocationCoordinate2DIsValid(candidate.coordinate),
              candidate.horizontalAccuracy >= 0 else {
            return false
        }
        guard let previous else { return true }
        let dt = candidate.timestamp.timeIntervalSince(previous.timestamp)
        // Reject duplicate or out-of-order timestamps
        guard dt > 0 else { return false }
        // Allow clean recovery after a temporary GPS signal outage (> 15s)
        if dt > 15.0 { return true }

        let dist = candidate.distance(from: previous)
        let accuracyAllowance = max(candidate.horizontalAccuracy, 20) + max(previous.horizontalAccuracy, 20)
        let maxPlausible = maxSpeedMetersPerSecond * dt + accuracyAllowance
        return dist <= maxPlausible
    }
}

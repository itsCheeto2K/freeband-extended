import CoreLocation
import Foundation

/// Parsed components from a user input containing an Open Location Code (Plus Code).
struct PlusCodeInput: Equatable {
    let code: String
    let street: String?
    let referenceLocality: String?
}

/// Decoded bounding area and center coordinate of a Full Open Location Code.
struct PlusCodeArea: Equatable {
    let southLatitude: Double
    let westLongitude: Double
    let northLatitude: Double
    let eastLongitude: Double
    let latitudeCenter: Double
    let longitudeCenter: Double
    let codeLength: Int

    var centerCoordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitudeCenter, longitude: longitudeCenter)
    }
}

/// Pure Swift implementation of the official Open Location Code (Plus Code) specification.
/// Supports short codes, full codes, 2/3/more characters after '+', `recoverNearest`, and `decode`.
enum OpenLocationCode {
    private static let alphabet = Array("23456789CFGHJMPQRVWX")
    private static let alphabetLookup: [Character: Int] = {
        var map: [Character: Int] = [:]
        for (i, ch) in alphabet.enumerated() {
            map[ch] = i
        }
        return map
    }()

    private static let separator: Character = "+"
    private static let separatorPosition = 8
    private static let paddingCharacter: Character = "0"
    private static let encodingBase = 20
    private static let pairCodeLength = 10
    private static let maxDigitCount = 15
    private static let gridRows = 5
    private static let gridColumns = 4
    private static let latitudeMax = 90.0
    private static let longitudeMax = 180.0
    private static let pairResolutions: [Double] = [20.0, 1.0, 0.05, 0.0025, 0.000125]
    private static let gridLatResolution = 0.000125
    private static let gridLonResolution = 0.000125

    // MARK: - Validation

    static func isValid(_ raw: String) -> Bool {
        let code = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard let sepIndex = code.firstIndex(of: separator) else { return false }
        let sepPos = code.distance(from: code.startIndex, to: sepIndex)

        // Only one separator allowed
        if code.lastIndex(of: separator) != sepIndex { return false }
        // Separator cannot be at odd index or past separatorPosition
        if sepPos > separatorPosition || sepPos % 2 == 1 { return false }
        // Code cannot be just "+"
        if code.count == 1 { return false }

        // Cannot have only one character after "+"
        let afterSepCount = code.count - sepPos - 1
        if afterSepCount == 1 { return false }

        // Validate padding characters before separator (if any)
        if let padFirst = code.firstIndex(of: paddingCharacter) {
            // Short codes cannot have padding
            if sepPos < separatorPosition { return false }
            let padStart = code.distance(from: code.startIndex, to: padFirst)
            if padStart == 0 || padStart % 2 == 1 { return false }
            // Padding must extend continuously up to the separator with nothing after '+'
            if afterSepCount > 0 { return false }
            let padSlice = code[padFirst..<sepIndex]
            if padSlice.contains(where: { $0 != paddingCharacter }) { return false }
        }

        // All non-separator, non-padding characters must be in the base-20 alphabet
        for ch in code where ch != separator && ch != paddingCharacter {
            if alphabetLookup[ch] == nil { return false }
        }
        return true
    }

    static func isShort(_ raw: String) -> Bool {
        guard isValid(raw) else { return false }
        let code = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard let sepIndex = code.firstIndex(of: separator) else { return false }
        let sepPos = code.distance(from: code.startIndex, to: sepIndex)
        return sepPos < separatorPosition
    }

    static func isFull(_ raw: String) -> Bool {
        guard isValid(raw), !isShort(raw) else { return false }
        let code = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let chars = Array(code)
        guard chars.count >= 2,
              let firstLat = alphabetLookup[chars[0]],
              let firstLon = alphabetLookup[chars[1]] else {
            return false
        }
        if Double(firstLat * encodingBase) >= latitudeMax * 2.0 { return false }
        if Double(firstLon * encodingBase) >= longitudeMax * 2.0 { return false }
        return true
    }

    // MARK: - Recover & Decode

    /// Recovers the nearest Full Open Location Code to `(referenceLatitude, referenceLongitude)`.
    static func recoverNearest(
        shortCode raw: String,
        referenceLatitude: Double,
        referenceLongitude: Double
    ) -> String? {
        let code = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if isFull(code) { return code }
        guard isShort(code) else { return nil }
        guard let sepIndex = code.firstIndex(of: separator) else { return nil }

        let refLat = min(max(referenceLatitude, -latitudeMax), latitudeMax)
        let refLon = normalizeLongitude(referenceLongitude)

        let paddingLength = separatorPosition - code.distance(from: code.startIndex, to: sepIndex)
        let resolution = pow(Double(encodingBase), 2.0 - Double(paddingLength / 2))
        let halfResolution = resolution / 2.0

        // Prefix from encoding reference coordinate at full precision
        let prefix = String(encode(latitude: refLat, longitude: refLon, codeLength: pairCodeLength).prefix(paddingLength))
        var recovered = prefix + code
        guard let area = decode(recovered) else { return nil }

        var latCenter = area.latitudeCenter
        var lonCenter = area.longitudeCenter

        if refLat + halfResolution < latCenter && latCenter - resolution >= -latitudeMax {
            latCenter -= resolution
        } else if refLat - halfResolution > latCenter && latCenter + resolution <= latitudeMax {
            latCenter += resolution
        }

        if refLon + halfResolution < lonCenter {
            lonCenter -= resolution
        } else if refLon - halfResolution > lonCenter {
            lonCenter += resolution
        }

        let targetLength = code.replacingOccurrences(of: String(separator), with: "").count + paddingLength
        return encode(latitude: latCenter, longitude: lonCenter, codeLength: max(targetLength, pairCodeLength))
    }

    /// Decodes a Full Open Location Code into its exact bounding box and center coordinate.
    static func decode(_ raw: String) -> PlusCodeArea? {
        guard isFull(raw) else { return nil }
        var clean = raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .uppercased()
            .replacingOccurrences(of: String(separator), with: "")
            .replacingOccurrences(of: String(paddingCharacter), with: "")

        if clean.count > maxDigitCount {
            clean = String(clean.prefix(maxDigitCount))
        }

        let chars = Array(clean)
        var southLat = 0.0
        var westLon = 0.0
        var latResolution = pairResolutions[0]
        var lonResolution = pairResolutions[0]

        var digit = 0
        while digit < min(chars.count, pairCodeLength) {
            guard let latVal = alphabetLookup[chars[digit]] else { return nil }
            let pairIdx = digit / 2
            latResolution = pairResolutions[pairIdx]
            southLat += Double(latVal) * latResolution

            if digit + 1 < chars.count {
                guard let lonVal = alphabetLookup[chars[digit + 1]] else { return nil }
                lonResolution = pairResolutions[pairIdx]
                westLon += Double(lonVal) * lonResolution
            }
            digit += 2
        }

        if chars.count > pairCodeLength {
            var gLatRes = gridLatResolution
            var gLonRes = gridLonResolution
            for i in pairCodeLength..<chars.count {
                guard let val = alphabetLookup[chars[i]] else { return nil }
                let row = val / gridColumns
                let col = val % gridColumns
                gLatRes /= Double(gridRows)
                gLonRes /= Double(gridColumns)
                southLat += Double(row) * gLatRes
                westLon += Double(col) * gLonRes
            }
            latResolution = gLatRes
            lonResolution = gLonRes
        }

        let latSouth = southLat - latitudeMax
        let lonWest = westLon - longitudeMax
        let latNorth = latSouth + latResolution
        let lonEast = lonWest + lonResolution

        return PlusCodeArea(
            southLatitude: latSouth,
            westLongitude: lonWest,
            northLatitude: latNorth,
            eastLongitude: lonEast,
            latitudeCenter: (latSouth + latNorth) / 2.0,
            longitudeCenter: (lonWest + lonEast) / 2.0,
            codeLength: chars.count
        )
    }

    // MARK: - Input Parsing

    /// Extracts a valid Plus Code plus optional street and reference locality from free-form text.
    /// Example: "GRCF+MJV, QLN2, Tháp Mười, Đồng Tháp, Việt Nam"
    /// -> code: "GRCF+MJV", street: "QLN2", referenceLocality: "Tháp Mười, Đồng Tháp, Việt Nam"
    static func extractComponents(from input: String) -> PlusCodeInput? {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.contains("+") else { return nil }

        // Match candidate Plus Code tokens (supports 2, 3, or more chars after '+')
        let pattern = #"(?<![A-Za-z0-9])[23456789CFGHJMPQRVWXcfghjmpqrvwx0]{2,8}\+[23456789CFGHJMPQRVWXcfghjmpqrvwx]{2,7}(?![A-Za-z0-9])"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: trimmed, range: NSRange(trimmed.startIndex..., in: trimmed)),
              let range = Range(match.range, in: trimmed) else {
            return nil
        }

        let candidate = String(trimmed[range]).uppercased()
        guard isValid(candidate) else { return nil }

        // Split remaining comma-separated segments after the Plus Code
        let after = String(trimmed[range.upperBound...])
            .trimmingCharacters(in: CharacterSet(charactersIn: " ,;-"))
        let before = String(trimmed[..<range.lowerBound])
            .trimmingCharacters(in: CharacterSet(charactersIn: " ,;-"))

        let rawTail = after.isEmpty ? before : after
        let segments = rawTail
            .components(separatedBy: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        if segments.isEmpty {
            return PlusCodeInput(code: candidate, street: nil, referenceLocality: nil)
        } else if segments.count >= 4 {
            // Example: [QLN2, Tháp Mười, Đồng Tháp, Việt Nam] -> drop street from locality query
            return PlusCodeInput(
                code: candidate,
                street: segments[0],
                referenceLocality: segments.dropFirst().joined(separator: ", ")
            )
        } else {
            return PlusCodeInput(
                code: candidate,
                street: nil,
                referenceLocality: segments.joined(separator: ", ")
            )
        }
    }

    // MARK: - Internal Encoder (used by recoverNearest)

    private static func encode(latitude: Double, longitude: Double, codeLength: Int) -> String {
        let clampedLength = min(max(codeLength, 2), maxDigitCount)
        var lat = min(max(latitude, -latitudeMax), latitudeMax)
        if lat == latitudeMax {
            lat -= computeLatitudePrecision(clampedLength)
        }
        var lon = normalizeLongitude(longitude)

        var adjLat = lat + latitudeMax
        var adjLon = lon + longitudeMax

        var result = ""
        var digit = 0
        while digit < min(clampedLength, pairCodeLength) {
            let res = pairResolutions[digit / 2]
            let latDigit = min(Int(floor(adjLat / res)), encodingBase - 1)
            let lonDigit = min(Int(floor(adjLon / res)), encodingBase - 1)
            adjLat -= Double(latDigit) * res
            adjLon -= Double(lonDigit) * res
            result.append(alphabet[latDigit])
            result.append(alphabet[lonDigit])
            digit += 2
            if digit == separatorPosition {
                result.append(separator)
            }
        }

        if clampedLength > pairCodeLength {
            var gLatRes = gridLatResolution
            var gLonRes = gridLonResolution
            for _ in pairCodeLength..<clampedLength {
                gLatRes /= Double(gridRows)
                gLonRes /= Double(gridColumns)
                let row = min(Int(floor(adjLat / gLatRes)), gridRows - 1)
                let col = min(Int(floor(adjLon / gLonRes)), gridColumns - 1)
                adjLat -= Double(row) * gLatRes
                adjLon -= Double(col) * gLonRes
                result.append(alphabet[row * gridColumns + col])
            }
        }

        return result
    }

    private static func computeLatitudePrecision(_ codeLength: Int) -> Double {
        if codeLength <= pairCodeLength {
            return pow(Double(encodingBase), floor(Double(codeLength) / -2.0 + 2.0))
        }
        return pow(Double(encodingBase), -3.0) / pow(Double(gridRows), Double(codeLength - pairCodeLength))
    }

    private static func normalizeLongitude(_ longitude: Double) -> Double {
        var lon = longitude
        while lon < -longitudeMax { lon += 360.0 }
        while lon >= longitudeMax { lon -= 360.0 }
        return lon
    }
}

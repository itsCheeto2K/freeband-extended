import CoreLocation
import Foundation
import MapKit

/// Resolves Google Maps share links (short URLs via redirect, full place/search/coordinate/directions URLs).
/// Strictly avoids HTML scraping, undocumented APIs, and never treats `@lat,lng` camera viewport
/// coordinates as a destination pin.
final class GoogleMapsURLResolver {
    enum ResolverError: LocalizedError {
        case noURLFound
        case unsupportedDomain
        case tooManyRedirects
        case networkFailed(String)
        case unresolvableLocation

        var errorDescription: String? {
            switch self {
            case .noURLFound:
                return "Không tìm thấy liên kết hợp lệ trong nội dung đã dán."
            case .unsupportedDomain:
                return "Liên kết không phải từ Google Maps."
            case .tooManyRedirects:
                return "Liên kết chuyển hướng quá nhiều lần."
            case .networkFailed(let detail):
                return "Không thể mở liên kết Google Maps: \(detail)"
            case .unresolvableLocation:
                return "Không trích xuất được tọa độ chính xác từ liên kết này."
            }
        }
    }

    private static let allowedHosts: Set<String> = [
        "maps.app.goo.gl",
        "goo.gl",
        "maps.google.com",
        "google.com",
        "www.google.com",
        "google.com.vn",
        "www.google.com.vn",
        "maps.google.com.vn"
    ]

    private static let shortHosts: Set<String> = [
        "maps.app.goo.gl",
        "goo.gl"
    ]

    private static let maxRedirects = 5
    private static let timeoutSeconds: TimeInterval = 8.0

    /// Extracts the first HTTP/HTTPS URL from plain text or raw link input.
    static func extractFirstURL(from input: String) -> URL? {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if let direct = URL(string: trimmed), let scheme = direct.scheme?.lowercased(),
           (scheme == "http" || scheme == "https"), direct.host != nil {
            return direct
        }
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else {
            return nil
        }
        let range = NSRange(trimmed.startIndex..., in: trimmed)
        for match in detector.matches(in: trimmed, options: [], range: range) {
            if let url = match.url, let scheme = url.scheme?.lowercased(),
               (scheme == "http" || scheme == "https") {
                return url
            }
        }
        return nil
    }

    static func isAllowedGoogleMapsURL(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(), (scheme == "http" || scheme == "https"),
              let host = url.host?.lowercased() else {
            return false
        }
        if allowedHosts.contains(host) {
            if host == "goo.gl" {
                return url.path.lowercased().hasPrefix("/maps")
            }
            if host.contains("google.") && !host.hasPrefix("maps.") {
                return url.path.lowercased().hasPrefix("/maps")
            }
            return true
        }
        return host.hasPrefix("maps.google.")
    }

    /// Full async resolution pipeline: Plus Code priority → URL extract → validate → redirects → parse → geocode fallback.
    func resolve(input: String, near region: MKCoordinateRegion? = nil) async -> ExternalLocationImport {
        // Priority 1: Direct Plus Code input (e.g. "GRCF+MJV, QLN2, Tháp Mười, Đồng Tháp, Việt Nam")
        if Self.extractFirstURL(from: input) == nil,
           let plusCodeInput = OpenLocationCode.extractComponents(from: input) {
            return await resolvePlusCode(plusCodeInput, original: input, resolvedURL: nil, near: region)
        }

        guard let initialURL = Self.extractFirstURL(from: input) else {
            return makeUnsupported(original: input, message: ResolverError.noURLFound.localizedDescription)
        }
        guard Self.isAllowedGoogleMapsURL(initialURL) else {
            return makeUnsupported(original: initialURL.absoluteString, message: ResolverError.unsupportedDomain.localizedDescription)
        }

        let resolvedURL: URL
        if let host = initialURL.host?.lowercased(), Self.shortHosts.contains(host) {
            do {
                resolvedURL = try await followRedirects(from: initialURL)
            } catch {
                return makeFailed(original: initialURL.absoluteString, message: error.localizedDescription)
            }
            guard Self.isAllowedGoogleMapsURL(resolvedURL) else {
                return makeUnsupported(original: initialURL.absoluteString, message: ResolverError.unsupportedDomain.localizedDescription)
            }
        } else {
            resolvedURL = initialURL
        }

        var parsed = Self.parseGoogleMapsURL(original: initialURL, resolved: resolvedURL)

        // Resolve missing directions endpoint coordinates via Plus Code priority or MKLocalSearch
        if parsed.importType == .directions {
            var resolvedOrigin = parsed.origin
            var resolvedDest = parsed.destination

            if let orig = resolvedOrigin, !orig.hasTrustedCoordinate {
                resolvedOrigin = await resolveEndpoint(orig, near: region)
            }
            if let dest = resolvedDest, !dest.hasTrustedCoordinate {
                resolvedDest = await resolveEndpoint(dest, near: region)
            }

            parsed = ExternalLocationImport(
                id: ExternalLocationImport.makeStableID(
                    resolvedURL: resolvedURL.absoluteString,
                    lat: resolvedDest?.latitude,
                    lon: resolvedDest?.longitude,
                    name: resolvedDest?.name
                ),
                sourceProvider: "Google Maps",
                originalURL: initialURL.absoluteString,
                resolvedURL: resolvedURL.absoluteString,
                importType: .directions,
                placeName: resolvedDest?.name,
                formattedAddress: nil,
                latitude: resolvedDest?.latitude,
                longitude: resolvedDest?.longitude,
                origin: resolvedOrigin,
                destination: resolvedDest,
                waypoints: parsed.waypoints,
                travelMode: parsed.travelMode,
                coordinateProvenance: resolvedDest?.provenance ?? .none,
                status: (resolvedDest?.hasTrustedCoordinate == true) ? .resolved : .failed,
                errorMessage: (resolvedDest?.hasTrustedCoordinate == true)
                    ? nil
                    : "Liên kết chỉ đường chưa có tọa độ điểm đến rõ ràng.",
                importedAt: Date()
            )
        }

        // Priority 2: Plus Code embedded inside Google Maps URL query or place name
        if parsed.importType != .directions && !parsed.hasTrustedCoordinate {
            let candidateText = parsed.placeName ?? parsed.formattedAddress
            if let text = candidateText,
               let plusCodeInput = OpenLocationCode.extractComponents(from: text) {
                return await resolvePlusCode(
                    plusCodeInput,
                    original: initialURL.absoluteString,
                    resolvedURL: resolvedURL.absoluteString,
                    near: region
                )
            }
        }

        // If URL gave a place name/address without trustworthy pin coordinates, try MKLocalSearch
        if parsed.importType != .directions && !parsed.hasTrustedCoordinate {
            let searchQuery = parsed.placeName ?? parsed.formattedAddress
            if let query = searchQuery?.trimmingCharacters(in: .whitespacesAndNewlines), !query.isEmpty {
                if let item = await geocodeBestMatch(query: query, near: region) {
                    let coord = item.placemark.coordinate
                    let resolvedName = parsed.placeName ?? item.name ?? query
                    let resolvedAddr = item.placemark.title ?? parsed.formattedAddress
                    let id = ExternalLocationImport.makeStableID(
                        resolvedURL: resolvedURL.absoluteString,
                        lat: coord.latitude,
                        lon: coord.longitude,
                        name: resolvedName
                    )
                    parsed = ExternalLocationImport(
                        id: id,
                        sourceProvider: "Google Maps",
                        originalURL: initialURL.absoluteString,
                        resolvedURL: resolvedURL.absoluteString,
                        importType: .place,
                        placeName: resolvedName,
                        formattedAddress: resolvedAddr,
                        latitude: coord.latitude,
                        longitude: coord.longitude,
                        origin: nil,
                        destination: nil,
                        waypoints: [],
                        travelMode: nil,
                        coordinateProvenance: .geocoded,
                        status: .resolved,
                        errorMessage: nil,
                        importedAt: Date()
                    )
                } else {
                    return makeFailed(
                        original: initialURL.absoluteString,
                        resolved: resolvedURL.absoluteString,
                        message: "Không tìm thấy tọa độ ghim chính xác cho \"\(query)\"."
                    )
                }
            }
        }

        return parsed
    }

    // MARK: - Pure URL Parser

    static func parseGoogleMapsURL(original: URL, resolved: URL) -> ExternalLocationImport {
        let rawString = resolved.absoluteString
        let components = URLComponents(url: resolved, resolvingAgainstBaseURL: false)
        let queryItems = components?.queryItems ?? []
        let path = resolved.path

        func param(_ name: String) -> String? {
            queryItems.first(where: { $0.name.lowercased() == name.lowercased() })?.value?
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .nilIfEmpty
        }

        // 1. Directions URL (api=1&origin=...&destination=... or /maps/dir/...)
        let isDirections = path.contains("/maps/dir") || param("destination") != nil || param("daddr") != nil
        if isDirections {
            return parseDirectionsURL(original: original, resolved: resolved, path: path, queryItems: queryItems)
        }

        // 2. Extract place name from /maps/place/<name>/
        let placeNameFromPath = extractPlaceName(from: path)

        // 3. Priority 1: explicit pin coordinates (!3d<lat>!4d<lng>)
        if let pin = extractBangPinCoordinates(from: rawString) {
            let name = placeNameFromPath ?? param("q") ?? param("query")
            let id = ExternalLocationImport.makeStableID(
                resolvedURL: rawString,
                lat: pin.latitude,
                lon: pin.longitude,
                name: name
            )
            return ExternalLocationImport(
                id: id,
                sourceProvider: "Google Maps",
                originalURL: original.absoluteString,
                resolvedURL: rawString,
                importType: name != nil ? .place : .coordinate,
                placeName: name,
                formattedAddress: nil,
                latitude: pin.latitude,
                longitude: pin.longitude,
                origin: nil,
                destination: nil,
                waypoints: [],
                travelMode: nil,
                coordinateProvenance: .placePin,
                status: .resolved,
                errorMessage: nil,
                importedAt: Date()
            )
        }

        // 4. Priority 2: explicit coordinate in q=, query=, or ll=
        for key in ["q", "query", "ll"] {
            if let value = param(key) {
                if let coord = parseCoordinatePair(value) {
                    let id = ExternalLocationImport.makeStableID(
                        resolvedURL: rawString,
                        lat: coord.latitude,
                        lon: coord.longitude,
                        name: placeNameFromPath
                    )
                    return ExternalLocationImport(
                        id: id,
                        sourceProvider: "Google Maps",
                        originalURL: original.absoluteString,
                        resolvedURL: rawString,
                        importType: .coordinate,
                        placeName: placeNameFromPath,
                        formattedAddress: nil,
                        latitude: coord.latitude,
                        longitude: coord.longitude,
                        origin: nil,
                        destination: nil,
                        waypoints: [],
                        travelMode: nil,
                        coordinateProvenance: .explicitCoordinate,
                        status: .resolved,
                        errorMessage: nil,
                        importedAt: Date()
                    )
                }
            }
        }

        // 5. Fallback: place name or address query WITHOUT trusting @lat,lng camera coordinates
        let nameOrAddress = placeNameFromPath ?? param("query") ?? param("q")
        if let text = nameOrAddress {
            let id = ExternalLocationImport.makeStableID(
                resolvedURL: rawString,
                lat: nil,
                lon: nil,
                name: text
            )
            return ExternalLocationImport(
                id: id,
                sourceProvider: "Google Maps",
                originalURL: original.absoluteString,
                resolvedURL: rawString,
                importType: .address,
                placeName: text,
                formattedAddress: text,
                latitude: nil,
                longitude: nil,
                origin: nil,
                destination: nil,
                waypoints: [],
                travelMode: nil,
                coordinateProvenance: extractCameraCoordinates(from: rawString) != nil ? .cameraViewport : .none,
                status: .needsDisambiguation,
                errorMessage: nil,
                importedAt: Date()
            )
        }

        return ExternalLocationImport(
            id: ExternalLocationImport.makeStableID(resolvedURL: rawString, lat: nil, lon: nil, name: nil),
            sourceProvider: "Google Maps",
            originalURL: original.absoluteString,
            resolvedURL: rawString,
            importType: .unsupported,
            placeName: nil,
            formattedAddress: nil,
            latitude: nil,
            longitude: nil,
            origin: nil,
            destination: nil,
            waypoints: [],
            travelMode: nil,
            coordinateProvenance: .none,
            status: .failed,
            errorMessage: ResolverError.unresolvableLocation.localizedDescription,
            importedAt: Date()
        )
    }

    private static func parseDirectionsURL(
        original: URL,
        resolved: URL,
        path: String,
        queryItems: [URLQueryItem]
    ) -> ExternalLocationImport {
        func param(_ name: String) -> String? {
            queryItems.first(where: { $0.name.lowercased() == name.lowercased() })?.value?
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .nilIfEmpty
        }

        var originEndpoint: ExternalEndpoint?
        var destEndpoint: ExternalEndpoint?
        var waypoints: [ExternalEndpoint] = []

        if let originRaw = param("origin") ?? param("saddr") {
            originEndpoint = makeEndpoint(from: originRaw, defaultProvenance: .origin)
        }
        if let destRaw = param("destination") ?? param("daddr") {
            destEndpoint = makeEndpoint(from: destRaw, defaultProvenance: .destination)
        }
        if let waypointsRaw = param("waypoints") {
            waypoints = waypointsRaw
                .components(separatedBy: "|")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
                .map { makeEndpoint(from: $0, defaultProvenance: .explicitCoordinate) }
        }

        // Parse /maps/dir/<origin>/<destination>/...
        if originEndpoint == nil || destEndpoint == nil {
            if let range = path.range(of: "/maps/dir/") {
                let tail = String(path[range.upperBound...])
                let parts = tail
                    .components(separatedBy: "/")
                    .map { $0.removingPercentEncoding ?? $0 }
                    .filter { !$0.isEmpty && !$0.hasPrefix("@") && !$0.hasPrefix("data=") }
                if parts.count >= 2 {
                    if originEndpoint == nil {
                        originEndpoint = makeEndpoint(from: parts[0], defaultProvenance: .origin)
                    }
                    if destEndpoint == nil {
                        destEndpoint = makeEndpoint(from: parts[1], defaultProvenance: .destination)
                    }
                } else if parts.count == 1, destEndpoint == nil {
                    destEndpoint = makeEndpoint(from: parts[0], defaultProvenance: .destination)
                }
            }
        }

        // Extract exact endpoint coordinates from Google Maps data= section (!1d<lon>!2d<lat>)
        let dataCoords = extractDataWaypointCoordinates(from: resolved.absoluteString)
        if dataCoords.count >= 2 {
            let originName = originEndpoint?.name ?? String(format: "%.5f, %.5f", dataCoords[0].latitude, dataCoords[0].longitude)
            let destName = destEndpoint?.name ?? String(format: "%.5f, %.5f", dataCoords[dataCoords.count - 1].latitude, dataCoords[dataCoords.count - 1].longitude)
            if originEndpoint?.hasTrustedCoordinate != true {
                originEndpoint = ExternalEndpoint(
                    name: originName,
                    latitude: dataCoords[0].latitude,
                    longitude: dataCoords[0].longitude,
                    provenance: .origin
                )
            }
            if destEndpoint?.hasTrustedCoordinate != true {
                let last = dataCoords[dataCoords.count - 1]
                destEndpoint = ExternalEndpoint(
                    name: destName,
                    latitude: last.latitude,
                    longitude: last.longitude,
                    provenance: .destination
                )
            }
            if dataCoords.count > 2 && waypoints.isEmpty {
                waypoints = dataCoords[1..<(dataCoords.count - 1)].map {
                    ExternalEndpoint(
                        name: String(format: "%.5f, %.5f", $0.latitude, $0.longitude),
                        latitude: $0.latitude,
                        longitude: $0.longitude,
                        provenance: .explicitCoordinate
                    )
                }
            }
        } else if dataCoords.count == 1, destEndpoint?.hasTrustedCoordinate != true {
            let d = dataCoords[0]
            let destName = destEndpoint?.name ?? String(format: "%.5f, %.5f", d.latitude, d.longitude)
            destEndpoint = ExternalEndpoint(
                name: destName,
                latitude: d.latitude,
                longitude: d.longitude,
                provenance: .destination
            )
        }

        let travelMode = parseTravelMode(param("travelmode") ?? param("dirflg"))
            ?? extractDataTravelMode(from: resolved.absoluteString)
        let id = ExternalLocationImport.makeStableID(
            resolvedURL: resolved.absoluteString,
            lat: destEndpoint?.latitude,
            lon: destEndpoint?.longitude,
            name: destEndpoint?.name
        )

        return ExternalLocationImport(
            id: id,
            sourceProvider: "Google Maps",
            originalURL: original.absoluteString,
            resolvedURL: resolved.absoluteString,
            importType: .directions,
            placeName: destEndpoint?.name,
            formattedAddress: nil,
            latitude: destEndpoint?.latitude,
            longitude: destEndpoint?.longitude,
            origin: originEndpoint,
            destination: destEndpoint,
            waypoints: waypoints,
            travelMode: travelMode,
            coordinateProvenance: destEndpoint?.provenance ?? .none,
            status: destEndpoint != nil ? .resolved : .failed,
            errorMessage: destEndpoint == nil ? "Không tìm thấy điểm đến trong liên kết chỉ đường." : nil,
            importedAt: Date()
        )
    }

    private static func makeEndpoint(from raw: String, defaultProvenance: CoordinateProvenance) -> ExternalEndpoint {
        let cleaned = raw.replacingOccurrences(of: "+", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        if let coord = parseCoordinatePair(cleaned) {
            return ExternalEndpoint(
                name: String(format: "%.5f, %.5f", coord.latitude, coord.longitude),
                latitude: coord.latitude,
                longitude: coord.longitude,
                provenance: defaultProvenance
            )
        }
        return ExternalEndpoint(name: cleaned, latitude: nil, longitude: nil, provenance: .none)
    }

    private static func parseTravelMode(_ raw: String?) -> ExternalTravelMode? {
        guard let lower = raw?.lowercased() else { return nil }
        switch lower {
        case "driving", "d": return .driving
        case "walking", "w": return .walking
        case "transit", "r": return .transit
        case "two-wheeler", "two_wheeler", "two-wheeler-motorcycle", "m": return .twoWheeler
        case "bicycling", "b": return .bicycling
        default: return nil
        }
    }

    private static func extractPlaceName(from path: String) -> String? {
        guard let range = path.range(of: "/maps/place/") else { return nil }
        let rest = String(path[range.upperBound...])
        guard let segment = rest.components(separatedBy: "/").first, !segment.isEmpty else { return nil }
        let decoded = segment
            .replacingOccurrences(of: "+", with: " ")
            .removingPercentEncoding ?? segment
        return decoded.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
    }

    /// Extracts endpoint coordinates from Google Maps `data=` section (`!1d<longitude>!2d<latitude>`).
    /// Note: longitude comes FIRST (`!1d`), latitude comes SECOND (`!2d`).
    private static func extractDataWaypointCoordinates(from urlString: String) -> [CLLocationCoordinate2D] {
        let pattern = #"!1d(-?\d+(?:\.\d+)?)!2d(-?\d+(?:\.\d+)?)"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let matches = regex.matches(in: urlString, range: NSRange(urlString.startIndex..., in: urlString))
        return matches.compactMap { match in
            guard let lonRange = Range(match.range(at: 1), in: urlString),
                  let latRange = Range(match.range(at: 2), in: urlString),
                  let lon = Double(urlString[lonRange]),
                  let lat = Double(urlString[latRange]),
                  isValidCoordinate(lat: lat, lon: lon) else {
                return nil
            }
            return CLLocationCoordinate2D(latitude: lat, longitude: lon)
        }
    }

    private static func extractDataTravelMode(from urlString: String) -> ExternalTravelMode? {
        let pattern = #"!3e(\d)"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: urlString, range: NSRange(urlString.startIndex..., in: urlString)),
              let range = Range(match.range(at: 1), in: urlString) else {
            return nil
        }
        switch urlString[range] {
        case "0": return .driving
        case "1": return .bicycling
        case "2": return .walking
        case "3": return .transit
        default: return nil
        }
    }

    private func resolveEndpoint(_ endpoint: ExternalEndpoint, near region: MKCoordinateRegion?) async -> ExternalEndpoint {
        // Priority 1: Plus Code inside endpoint text
        if let plusCode = OpenLocationCode.extractComponents(from: endpoint.name) {
            let resolved = await resolvePlusCode(plusCode, original: endpoint.name, resolvedURL: nil, near: region)
            if let lat = resolved.latitude, let lon = resolved.longitude, resolved.status == .resolved {
                return ExternalEndpoint(name: endpoint.name, latitude: lat, longitude: lon, provenance: .explicitCoordinate)
            }
        }
        // Priority 2: MKLocalSearch fallback for Vietnamese address/name
        if let item = await geocodeBestMatch(query: endpoint.name, near: region) {
            let c = item.placemark.coordinate
            return ExternalEndpoint(name: endpoint.name, latitude: c.latitude, longitude: c.longitude, provenance: .geocoded)
        }
        return endpoint
    }

    /// Extracts true place pin coordinates from `!3d<lat>!4d<lng>`.
    private static func extractBangPinCoordinates(from urlString: String) -> CLLocationCoordinate2D? {
        let pattern = #"!3d(-?\d+(?:\.\d+)?)!4d(-?\d+(?:\.\d+)?)"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: urlString, range: NSRange(urlString.startIndex..., in: urlString)),
              let latRange = Range(match.range(at: 1), in: urlString),
              let lonRange = Range(match.range(at: 2), in: urlString),
              let lat = Double(urlString[latRange]),
              let lon = Double(urlString[lonRange]),
              isValidCoordinate(lat: lat, lon: lon) else {
            return nil
        }
        return CLLocationCoordinate2D(latitude: lat, longitude: lon)
    }

    /// Extracts camera/viewport center from `@<lat>,<lng>` (used ONLY to record provenance, never as destination).
    private static func extractCameraCoordinates(from urlString: String) -> CLLocationCoordinate2D? {
        let pattern = #"@(-?\d+(?:\.\d+)?),(-?\d+(?:\.\d+)?)"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: urlString, range: NSRange(urlString.startIndex..., in: urlString)),
              let latRange = Range(match.range(at: 1), in: urlString),
              let lonRange = Range(match.range(at: 2), in: urlString),
              let lat = Double(urlString[latRange]),
              let lon = Double(urlString[lonRange]),
              isValidCoordinate(lat: lat, lon: lon) else {
            return nil
        }
        return CLLocationCoordinate2D(latitude: lat, longitude: lon)
    }

    private static func parseCoordinatePair(_ text: String) -> CLLocationCoordinate2D? {
        let pattern = #"^\s*(-?\d+(?:\.\d+)?)\s*,\s*(-?\d+(?:\.\d+)?)\s*$"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let latRange = Range(match.range(at: 1), in: text),
              let lonRange = Range(match.range(at: 2), in: text),
              let lat = Double(text[latRange]),
              let lon = Double(text[lonRange]),
              isValidCoordinate(lat: lat, lon: lon) else {
            return nil
        }
        return CLLocationCoordinate2D(latitude: lat, longitude: lon)
    }

    private static func isValidCoordinate(lat: Double, lon: Double) -> Bool {
        (-90...90).contains(lat) && (-180...180).contains(lon)
    }

    // MARK: - Networking & Geocode Fallback

    private func followRedirects(from url: URL) async throws -> URL {
        let delegate = LimitedRedirectDelegate(maxRedirects: Self.maxRedirects)
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = Self.timeoutSeconds
        config.timeoutIntervalForResource = Self.timeoutSeconds
        let session = URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }

        var request = URLRequest(url: url)
        request.httpMethod = "HEAD"
        request.timeoutInterval = Self.timeoutSeconds

        do {
            let (_, response) = try await session.data(for: request)
            return response.url ?? url
        } catch {
            // Some shorteners reject HEAD; fall back to GET
            request.httpMethod = "GET"
            let (_, response) = try await session.data(for: request)
            return response.url ?? url
        }
    }

    private func geocodeBestMatch(query: String, near region: MKCoordinateRegion?) async -> MKMapItem? {
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = query
        if let region {
            request.region = region
        }
        do {
            let response = try await MKLocalSearch(request: request).start()
            return response.mapItems.first
        } catch {
            return nil
        }
    }

    /// Resolves a Full or Short Open Location Code (Plus Code).
    /// Always returns the decoded center coordinate — never the street/locality geocoded coordinate,
    /// and never silently falls back to normal address search on failure.
    func resolvePlusCode(
        _ parsed: PlusCodeInput,
        original: String,
        resolvedURL: String?,
        near region: MKCoordinateRegion?
    ) async -> ExternalLocationImport {
        let fullCode: String
        let provenance: CoordinateProvenance

        if OpenLocationCode.isFull(parsed.code) {
            fullCode = parsed.code.uppercased()
            provenance = .explicitCoordinate
        } else if OpenLocationCode.isShort(parsed.code) {
            let referenceCoord: CLLocationCoordinate2D?
            if let locality = parsed.referenceLocality, !locality.isEmpty {
                // Use reference locality ONLY (street like QLN2 is intentionally dropped)
                if let localityItem = await geocodeBestMatch(query: locality, near: region) {
                    referenceCoord = localityItem.placemark.coordinate
                } else {
                    referenceCoord = nil
                }
            } else {
                referenceCoord = region?.center
            }

            guard let ref = referenceCoord,
                  let recovered = OpenLocationCode.recoverNearest(
                    shortCode: parsed.code,
                    referenceLatitude: ref.latitude,
                    referenceLongitude: ref.longitude
                  ) else {
                return makeFailed(
                    original: original,
                    resolved: resolvedURL,
                    message: "Không thể khôi phục Plus Code ngắn \"\(parsed.code)\". Vui lòng thêm tên khu vực (ví dụ: Tháp Mười, Đồng Tháp)."
                )
            }
            fullCode = recovered
            provenance = .explicitCoordinate
        } else {
            return makeFailed(
                original: original,
                resolved: resolvedURL,
                message: "Plus Code không hợp lệ: \"\(parsed.code)\"."
            )
        }

        guard let area = OpenLocationCode.decode(fullCode) else {
            return makeFailed(
                original: original,
                resolved: resolvedURL,
                message: "Không thể giải mã Plus Code \"\(fullCode)\"."
            )
        }

        let center = area.centerCoordinate
        let displaySubtitle = [parsed.street, parsed.referenceLocality]
            .compactMap { $0 }
            .filter { !$0.isEmpty }
            .joined(separator: ", ")

        let id = ExternalLocationImport.makeStableID(
            resolvedURL: resolvedURL ?? fullCode,
            lat: center.latitude,
            lon: center.longitude,
            name: parsed.code
        )

        return ExternalLocationImport(
            id: id,
            sourceProvider: "Plus Code · \(fullCode)",
            originalURL: original,
            resolvedURL: resolvedURL,
            importType: .coordinate,
            placeName: parsed.code,
            formattedAddress: displaySubtitle.isEmpty ? fullCode : displaySubtitle,
            latitude: center.latitude,
            longitude: center.longitude,
            origin: nil,
            destination: nil,
            waypoints: [],
            travelMode: nil,
            coordinateProvenance: provenance,
            status: .resolved,
            errorMessage: nil,
            importedAt: Date()
        )
    }

    private func makeUnsupported(original: String, message: String) -> ExternalLocationImport {
        ExternalLocationImport(
            id: ExternalLocationImport.makeStableID(resolvedURL: original, lat: nil, lon: nil, name: nil),
            sourceProvider: "Google Maps",
            originalURL: original,
            resolvedURL: nil,
            importType: .unsupported,
            placeName: nil,
            formattedAddress: nil,
            latitude: nil,
            longitude: nil,
            origin: nil,
            destination: nil,
            waypoints: [],
            travelMode: nil,
            coordinateProvenance: .none,
            status: .unsupported,
            errorMessage: message,
            importedAt: Date()
        )
    }

    private func makeFailed(original: String, resolved: String? = nil, message: String) -> ExternalLocationImport {
        ExternalLocationImport(
            id: ExternalLocationImport.makeStableID(resolvedURL: resolved ?? original, lat: nil, lon: nil, name: nil),
            sourceProvider: "Google Maps",
            originalURL: original,
            resolvedURL: resolved,
            importType: .unsupported,
            placeName: nil,
            formattedAddress: nil,
            latitude: nil,
            longitude: nil,
            origin: nil,
            destination: nil,
            waypoints: [],
            travelMode: nil,
            coordinateProvenance: .none,
            status: .failed,
            errorMessage: message,
            importedAt: Date()
        )
    }
}

private final class LimitedRedirectDelegate: NSObject, URLSessionTaskDelegate {
    private let maxRedirects: Int
    private var count = 0

    init(maxRedirects: Int) {
        self.maxRedirects = maxRedirects
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        count += 1
        guard count <= maxRedirects,
              let url = request.url,
              GoogleMapsURLResolver.isAllowedGoogleMapsURL(url) else {
            completionHandler(nil)
            return
        }
        completionHandler(request)
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}

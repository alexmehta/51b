import Foundation

public struct ACTransitClient: TransitDataSource, Sendable {
    private static let baseURL = "https://api.actransit.org/transit"
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func fetchPredictions(for stops: [TrackedStop], token: String) async throws -> [String: [BusPrediction]] {
        let cleanToken = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanToken.isEmpty else {
            throw TransitAPIError.missingToken(.acTransit)
        }

        var uniqueStopIds: [String] = []
        var seen = Set<String>()
        for stop in stops where stop.isEnabled {
            let sid = stop.trimmedStopId
            guard !sid.isEmpty, seen.insert(sid).inserted else { continue }
            uniqueStopIds.append(sid)
        }

        guard !uniqueStopIds.isEmpty else {
            return [:]
        }

        var combined: [String: [BusPrediction]] = [:]
        let now = Date()

        // BusTime prediction endpoint accepts up to 10 comma-separated stop IDs per request.
        for start in stride(from: 0, to: uniqueStopIds.count, by: 10) {
            let chunk = Array(uniqueStopIds[start ..< min(start + 10, uniqueStopIds.count)])
            let url = try buildURL(
                path: "/actrealtime/prediction",
                queryItems: [
                    URLQueryItem(name: "stpid", value: chunk.joined(separator: ",")),
                    URLQueryItem(name: "token", value: cleanToken)
                ]
            )
            let data = try await TransitJSONHelper.performGET(url: url, source: .acTransit, session: session)
            let parsed = try Self.parsePredictions(data: data, now: now)
            for (stopId, items) in parsed {
                combined[stopId, default: []].append(contentsOf: items)
            }
        }

        for (stopId, items) in combined {
            combined[stopId] = items.sorted {
                if $0.minutes != $1.minutes { return $0.minutes < $1.minutes }
                return ($0.predictedTime ?? .distantFuture) < ($1.predictedTime ?? .distantFuture)
            }
        }
        return combined
    }

    public func fetchRoutes(token: String) async throws -> [TransitRoute] {
        let cleanToken = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanToken.isEmpty else {
            throw TransitAPIError.missingToken(.acTransit)
        }
        let url = try buildURL(
            path: "/routes",
            queryItems: [URLQueryItem(name: "token", value: cleanToken)]
        )
        let data = try await TransitJSONHelper.performGET(url: url, source: .acTransit, session: session)
        return try Self.parseRoutes(data: data)
    }

    public func fetchDirections(for route: String, token: String) async throws -> [RouteDirection] {
        let cleanToken = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanToken.isEmpty else {
            throw TransitAPIError.missingToken(.acTransit)
        }
        let cleanRoute = route.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !cleanRoute.isEmpty else {
            return []
        }

        let realtimeURL = try buildURL(
            path: "/actrealtime/direction",
            queryItems: [
                URLQueryItem(name: "rt", value: cleanRoute),
                URLQueryItem(name: "token", value: cleanToken)
            ]
        )
        let data = try await TransitJSONHelper.performGET(url: realtimeURL, source: .acTransit, session: session)
        let directions = try Self.parseDirections(data: data)
        if !directions.isEmpty {
            return directions
        }

        let encodedRoute = cleanRoute.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? cleanRoute
        let restURL = try buildURL(
            path: "/route/\(encodedRoute)/directions",
            queryItems: [URLQueryItem(name: "token", value: cleanToken)]
        )
        let restData = try await TransitJSONHelper.performGET(url: restURL, source: .acTransit, session: session)
        return try Self.parseDirections(data: restData)
    }

    public func fetchStops(route: String?, direction: String?, token: String) async throws -> [TransitStopInfo] {
        let cleanToken = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanToken.isEmpty else {
            throw TransitAPIError.missingToken(.acTransit)
        }

        let cleanRoute = route?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() ?? ""
        let cleanDir = direction?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        if !cleanRoute.isEmpty && !cleanDir.isEmpty {
            let realtimeURL = try buildURL(
                path: "/actrealtime/stop",
                queryItems: [
                    URLQueryItem(name: "rt", value: cleanRoute),
                    URLQueryItem(name: "dir", value: cleanDir),
                    URLQueryItem(name: "token", value: cleanToken)
                ]
            )
            let data = try await TransitJSONHelper.performGET(url: realtimeURL, source: .acTransit, session: session)
            let parsed = try Self.parseStops(data: data)
            if !parsed.isEmpty {
                return parsed
            }
        }

        if !cleanRoute.isEmpty {
            let encodedRoute = cleanRoute.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? cleanRoute
            var query = [URLQueryItem(name: "token", value: cleanToken)]
            if !cleanDir.isEmpty {
                query.append(URLQueryItem(name: "direction", value: cleanDir))
            }
            let restURL = try buildURL(path: "/route/\(encodedRoute)/stops/Current", queryItems: query)
            let restData = try await TransitJSONHelper.performGET(url: restURL, source: .acTransit, session: session)
            return try Self.parseStops(data: restData)
        }

        let allStopsURL = try buildURL(
            path: "/stops",
            queryItems: [URLQueryItem(name: "token", value: cleanToken)]
        )
        let allData = try await TransitJSONHelper.performGET(url: allStopsURL, source: .acTransit, session: session)
        return try Self.parseStops(data: allData)
    }

    public func testConnection(token: String) async throws {
        let routes = try await fetchRoutes(token: token)
        if routes.isEmpty {
            throw TransitAPIError.decodingFailed("AC Transit returned zero routes.")
        }
    }

    private func buildURL(path: String, queryItems: [URLQueryItem]) throws -> URL {
        guard var components = URLComponents(string: Self.baseURL + path) else {
            throw TransitAPIError.networkError("Invalid AC Transit URL path: \(path)")
        }
        components.queryItems = queryItems
        guard let url = components.url else {
            throw TransitAPIError.networkError("Failed to construct AC Transit URL")
        }
        return url
    }

    public static func parsePredictions(data: Data, now: Date = Date()) throws -> [String: [BusPrediction]] {
        let cleanData = TransitJSONHelper.stripUTF8BOM(data)
        let wrapper: BusTimePredictionEnvelope
        do {
            wrapper = try JSONDecoder().decode(BusTimePredictionEnvelope.self, from: cleanData)
        } catch {
            throw TransitAPIError.decodingFailed(error.localizedDescription)
        }

        let response = wrapper.bustimeResponse
        if let errors = response.error?.values {
            for err in errors {
                let msg = err.msg ?? ""
                if isAuthErrorMessage(msg) {
                    throw TransitAPIError.invalidToken(.acTransit, msg)
                }
            }
        }

        let rawPredictions = response.prd?.values ?? []
        var grouped: [String: [BusPrediction]] = [:]

        for (index, item) in rawPredictions.enumerated() {
            let stopId = item.stpid?.value.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !stopId.isEmpty else { continue }

            let route = item.rt?.value.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() ?? ""
            let stopName = item.stpnm ?? ""
            let direction = item.rtdir ?? ""
            let destination = item.des ?? direction
            let vehicleId = item.vid?.value
            let rawCountdown = (item.prdctdn?.value ?? "").trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            let predictedDate = item.prdtm.flatMap(parseBusTimeDate)

            let isDue = rawCountdown == "DUE"
            let isDelayed = (item.dly?.value == true) || rawCountdown == "DLY"

            let minutes: Int
            if isDue {
                minutes = 0
            } else if let parsedMinutes = Int(rawCountdown) {
                minutes = max(0, parsedMinutes)
            } else if let predictedDate {
                minutes = max(0, Int(floor(predictedDate.timeIntervalSince(now) / 60)))
            } else {
                minutes = 0
            }

            let prediction = BusPrediction(
                id: "\(stopId)-\(route)-\(vehicleId ?? "v")-\(item.prdtm ?? rawCountdown)-\(index)",
                stopId: stopId,
                stopName: stopName,
                route: route,
                direction: direction,
                destination: destination,
                minutes: minutes,
                isDue: isDue || minutes == 0,
                isDelayed: isDelayed,
                predictedTime: predictedDate,
                vehicleId: vehicleId,
                fetchedAt: now
            )
            grouped[stopId, default: []].append(prediction)
        }

        for (stopId, items) in grouped {
            grouped[stopId] = items.sorted {
                if $0.minutes != $1.minutes { return $0.minutes < $1.minutes }
                return ($0.predictedTime ?? .distantFuture) < ($1.predictedTime ?? .distantFuture)
            }
        }
        return grouped
    }

    public static func parseRoutes(data: Data) throws -> [TransitRoute] {
        let cleanData = TransitJSONHelper.stripUTF8BOM(data)
        let decoded: [ACRouteDTO]
        do {
            decoded = try JSONDecoder().decode([ACRouteDTO].self, from: cleanData)
        } catch {
            throw TransitAPIError.decodingFailed(error.localizedDescription)
        }

        return decoded
            .compactMap { dto -> TransitRoute? in
                let id = (dto.RouteId ?? dto.Name ?? "").trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
                guard !id.isEmpty else { return nil }
                return TransitRoute(
                    routeId: id,
                    name: dto.Name ?? id,
                    description: dto.Description ?? ""
                )
            }
            .sorted { $0.routeId.localizedStandardCompare($1.routeId) == .orderedAscending }
    }

    public static func parseDirections(data: Data) throws -> [RouteDirection] {
        let cleanData = TransitJSONHelper.stripUTF8BOM(data)
        let decoder = JSONDecoder()

        if let envelope = try? decoder.decode(BusTimeDirectionEnvelope.self, from: cleanData) {
            if let errors = envelope.bustimeResponse.error?.values {
                for err in errors where isAuthErrorMessage(err.msg ?? "") {
                    throw TransitAPIError.invalidToken(.acTransit, err.msg ?? "")
                }
            }
            let entries = envelope.bustimeResponse.directions?.values ?? []
            let mapped = entries.compactMap { entry -> RouteDirection? in
                let id = entry.id.trimmingCharacters(in: .whitespacesAndNewlines)
                let name = entry.name.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !id.isEmpty || !name.isEmpty else { return nil }
                return RouteDirection(id: id.isEmpty ? name : id, name: name.isEmpty ? id : name)
            }
            if !mapped.isEmpty {
                return mapped
            }
        }

        if let strings = try? decoder.decode([String].self, from: cleanData) {
            return strings
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
                .map { RouteDirection(id: $0, name: $0) }
        }

        throw TransitAPIError.decodingFailed("Unexpected direction response format.")
    }

    public static func parseStops(data: Data) throws -> [TransitStopInfo] {
        let cleanData = TransitJSONHelper.stripUTF8BOM(data)
        let decoder = JSONDecoder()

        if let envelope = try? decoder.decode(BusTimeStopEnvelope.self, from: cleanData) {
            if let errors = envelope.bustimeResponse.error?.values {
                for err in errors where isAuthErrorMessage(err.msg ?? "") {
                    throw TransitAPIError.invalidToken(.acTransit, err.msg ?? "")
                }
            }
            let items = envelope.bustimeResponse.stops?.values ?? []
            return items.compactMap { dto in
                let id = dto.stpid.value.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !id.isEmpty else { return nil }
                return TransitStopInfo(
                    stopId: id,
                    name: dto.stpnm ?? "Stop \(id)",
                    latitude: dto.lat?.value,
                    longitude: dto.lon?.value
                )
            }
        }

        if let restStops = try? decoder.decode([ACRestStopDTO].self, from: cleanData) {
            return restStops.compactMap { dto in
                let id = dto.StopId.value.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !id.isEmpty else { return nil }
                return TransitStopInfo(
                    stopId: id,
                    name: dto.Name ?? "Stop \(id)",
                    latitude: dto.Latitude?.value,
                    longitude: dto.Longitude?.value
                )
            }
        }

        if let grouped = try? decoder.decode([ACRouteStopsGroupDTO].self, from: cleanData) {
            var seen = Set<String>()
            var result: [TransitStopInfo] = []
            for group in grouped {
                for dto in group.Stops {
                    let id = dto.StopId.value.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !id.isEmpty, seen.insert(id).inserted else { continue }
                    result.append(
                        TransitStopInfo(
                            stopId: id,
                            name: dto.Name ?? "Stop \(id)",
                            latitude: dto.Latitude?.value,
                            longitude: dto.Longitude?.value
                        )
                    )
                }
            }
            return result
        }

        throw TransitAPIError.decodingFailed("Unexpected stop list response format.")
    }

    private static func isAuthErrorMessage(_ message: String) -> Bool {
        let lower = message.lowercased()
        return lower.contains("invalid") && (lower.contains("key") || lower.contains("token"))
            || lower.contains("unauthorized")
            || lower.contains("forbidden")
    }

    private static func parseBusTimeDate(_ raw: String) -> Date? {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd HH:mm"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "America/Los_Angeles")
        return formatter.date(from: raw.trimmingCharacters(in: .whitespacesAndNewlines))
    }
}

private struct BusTimePredictionEnvelope: Decodable {
    let bustimeResponse: BusTimePredictionBody

    enum CodingKeys: String, CodingKey {
        case bustimeResponse = "bustime-response"
    }
}

private struct BusTimePredictionBody: Decodable {
    let prd: SingleOrArray<ACRealtimePredictionDTO>?
    let error: SingleOrArray<ACRealtimeErrorDTO>?
}

private struct ACRealtimePredictionDTO: Decodable {
    let stpid: FlexibleString?
    let stpnm: String?
    let rt: FlexibleString?
    let rtdir: String?
    let des: String?
    let prdctdn: FlexibleString?
    let prdtm: String?
    let vid: FlexibleString?
    let dly: FlexibleBool?
}

private struct ACRealtimeErrorDTO: Decodable {
    let msg: String?
}

private struct ACRouteDTO: Decodable {
    let RouteId: String?
    let Name: String?
    let Description: String?
}

private struct BusTimeDirectionEnvelope: Decodable {
    let bustimeResponse: BusTimeDirectionBody

    enum CodingKeys: String, CodingKey {
        case bustimeResponse = "bustime-response"
    }
}

private struct BusTimeDirectionBody: Decodable {
    let directions: SingleOrArray<ACRealtimeDirectionEntry>?
    let error: SingleOrArray<ACRealtimeErrorDTO>?
}

private struct ACRealtimeDirectionEntry: Decodable {
    let id: String
    let name: String

    enum CodingKeys: String, CodingKey {
        case id, name, dir
    }

    init(from decoder: Decoder) throws {
        if let container = try? decoder.singleValueContainer(),
           let str = try? container.decode(String.self) {
            id = str
            name = str
            return
        }
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let decodedId = try container.decodeIfPresent(String.self, forKey: .id)
            ?? container.decodeIfPresent(String.self, forKey: .dir)
            ?? ""
        let decodedName = try container.decodeIfPresent(String.self, forKey: .name) ?? decodedId
        id = decodedId
        name = decodedName
    }
}

private struct BusTimeStopEnvelope: Decodable {
    let bustimeResponse: BusTimeStopBody

    enum CodingKeys: String, CodingKey {
        case bustimeResponse = "bustime-response"
    }
}

private struct BusTimeStopBody: Decodable {
    let stops: SingleOrArray<ACRealtimeStopDTO>?
    let error: SingleOrArray<ACRealtimeErrorDTO>?
}

private struct ACRealtimeStopDTO: Decodable {
    let stpid: FlexibleString
    let stpnm: String?
    let lat: FlexibleDouble?
    let lon: FlexibleDouble?
}

private struct ACRestStopDTO: Decodable {
    let StopId: FlexibleString
    let Name: String?
    let Latitude: FlexibleDouble?
    let Longitude: FlexibleDouble?
}

private struct ACRouteStopsGroupDTO: Decodable {
    let Direction: String?
    let Destination: String?
    let Stops: [ACRestStopDTO]
}

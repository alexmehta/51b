import Foundation

public struct FiveElevenClient: TransitDataSource, Sendable {
    private static let baseURL = "https://api.511.org/transit"
    private let operatorId: String
    private let session: URLSession

    public init(operatorId: String = "AC", session: URLSession = .shared) {
        let clean = operatorId.trimmingCharacters(in: .whitespacesAndNewlines)
        self.operatorId = clean.isEmpty ? "AC" : clean.uppercased()
        self.session = session
    }

    public func fetchPredictions(for stops: [TrackedStop], token: String) async throws -> [String: [BusPrediction]] {
        let cleanToken = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanToken.isEmpty else {
            throw TransitAPIError.missingToken(.fiveEleven)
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

        let now = Date()
        let opId = operatorId
        let activeSession = session

        return try await withThrowingTaskGroup(of: (String, [BusPrediction]).self) { group in
            for stopId in uniqueStopIds {
                group.addTask {
                    let url = try Self.buildURL(
                        path: "/StopMonitoring",
                        queryItems: [
                            URLQueryItem(name: "api_key", value: cleanToken),
                            URLQueryItem(name: "agency", value: opId),
                            URLQueryItem(name: "stopcode", value: stopId),
                            URLQueryItem(name: "format", value: "json")
                        ]
                    )
                    let data = try await TransitJSONHelper.performGET(url: url, source: .fiveEleven, session: activeSession)
                    let predictions = try Self.parseStopMonitoring(data: data, requestedStopId: stopId, now: now)
                    return (stopId, predictions)
                }
            }

            var results: [String: [BusPrediction]] = [:]
            for try await (stopId, predictions) in group {
                results[stopId] = predictions
            }
            return results
        }
    }

    public func fetchRoutes(token: String) async throws -> [TransitRoute] {
        let cleanToken = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanToken.isEmpty else {
            throw TransitAPIError.missingToken(.fiveEleven)
        }

        let url = try Self.buildURL(
            path: "/lines",
            queryItems: [
                URLQueryItem(name: "api_key", value: cleanToken),
                URLQueryItem(name: "operator_id", value: operatorId),
                URLQueryItem(name: "format", value: "json")
            ]
        )
        let data = try await TransitJSONHelper.performGET(url: url, source: .fiveEleven, session: session)
        return try Self.parseLines(data: data)
    }

    public func fetchDirections(for route: String, token: String) async throws -> [RouteDirection] {
        []
    }

    public func fetchStops(route: String?, direction: String?, token: String) async throws -> [TransitStopInfo] {
        let cleanToken = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanToken.isEmpty else {
            throw TransitAPIError.missingToken(.fiveEleven)
        }

        let url = try Self.buildURL(
            path: "/stops",
            queryItems: [
                URLQueryItem(name: "api_key", value: cleanToken),
                URLQueryItem(name: "operator_id", value: operatorId),
                URLQueryItem(name: "format", value: "json")
            ]
        )
        let data = try await TransitJSONHelper.performGET(url: url, source: .fiveEleven, session: session)
        return try Self.parseStops(data: data)
    }

    public func testConnection(token: String) async throws {
        _ = try await fetchRoutes(token: token)
    }

    private static func buildURL(path: String, queryItems: [URLQueryItem]) throws -> URL {
        guard var components = URLComponents(string: baseURL + path) else {
            throw TransitAPIError.networkError("Invalid 511 URL path: \(path)")
        }
        components.queryItems = queryItems
        guard let url = components.url else {
            throw TransitAPIError.networkError("Failed to construct 511 URL")
        }
        return url
    }

    public static func parseStopMonitoring(
        data: Data,
        requestedStopId: String,
        now: Date = Date()
    ) throws -> [BusPrediction] {
        let cleanData = TransitJSONHelper.stripUTF8BOM(data)
        let envelope: SIRIStopMonitoringEnvelope
        do {
            envelope = try JSONDecoder().decode(SIRIStopMonitoringEnvelope.self, from: cleanData)
        } catch {
            throw TransitAPIError.decodingFailed(error.localizedDescription)
        }

        let deliveries = envelope.ServiceDelivery?.StopMonitoringDelivery?.values ?? []
        var predictions: [BusPrediction] = []

        for delivery in deliveries {
            let visits = delivery.MonitoredStopVisit?.values ?? []
            for (index, visit) in visits.enumerated() {
                guard let journey = visit.MonitoredVehicleJourney else { continue }
                let call = journey.MonitoredCall

                let stopId = (call?.StopPointRef?.value ?? visit.MonitoringRef?.value ?? requestedStopId)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                let stopName = call?.StopPointName?.value ?? ""

                let lineRef = journey.LineRef?.value.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let published = journey.PublishedLineName?.value.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let route = (!lineRef.isEmpty ? lineRef : published).uppercased()
                guard !route.isEmpty else { continue }

                let direction = journey.DirectionRef?.value ?? ""
                let destination = journey.DestinationName?.value ?? direction
                let vehicleId = journey.VehicleRef?.value

                let rawTimestamp = call?.ExpectedArrivalTime
                    ?? call?.ExpectedDepartureTime
                    ?? call?.AimedArrivalTime
                    ?? call?.AimedDepartureTime

                guard let rawTimestamp, let targetDate = parseISO8601(rawTimestamp) else { continue }
                let deltaSeconds = targetDate.timeIntervalSince(now)
                guard deltaSeconds >= -120 else { continue }

                let minutes = max(0, Int(floor(deltaSeconds / 60)))
                let isDue = deltaSeconds < 60

                predictions.append(
                    BusPrediction(
                        id: "\(stopId)-\(route)-\(vehicleId ?? "v")-\(rawTimestamp)-\(index)",
                        stopId: stopId,
                        stopName: stopName,
                        route: route,
                        direction: direction,
                        destination: destination,
                        minutes: minutes,
                        isDue: isDue,
                        isDelayed: false,
                        predictedTime: targetDate,
                        vehicleId: vehicleId,
                        fetchedAt: now
                    )
                )
            }
        }

        return predictions.sorted {
            if $0.minutes != $1.minutes { return $0.minutes < $1.minutes }
            return ($0.predictedTime ?? .distantFuture) < ($1.predictedTime ?? .distantFuture)
        }
    }

    public static func parseLines(data: Data) throws -> [TransitRoute] {
        let cleanData = TransitJSONHelper.stripUTF8BOM(data)
        let decoded: [FiveElevenLineDTO]
        do {
            decoded = try JSONDecoder().decode([FiveElevenLineDTO].self, from: cleanData)
        } catch {
            throw TransitAPIError.decodingFailed(error.localizedDescription)
        }

        return decoded
            .compactMap { dto -> TransitRoute? in
                let id = (dto.Id?.value ?? dto.PublicCode?.value ?? "").trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
                guard !id.isEmpty else { return nil }
                return TransitRoute(routeId: id, name: dto.Name ?? id)
            }
            .sorted { $0.routeId.localizedStandardCompare($1.routeId) == .orderedAscending }
    }

    public static func parseStops(data: Data) throws -> [TransitStopInfo] {
        let cleanData = TransitJSONHelper.stripUTF8BOM(data)
        let decoded: FiveElevenStopsEnvelope
        do {
            decoded = try JSONDecoder().decode(FiveElevenStopsEnvelope.self, from: cleanData)
        } catch {
            throw TransitAPIError.decodingFailed(error.localizedDescription)
        }

        let stopPoints = decoded.Contents?.dataObjects?.ScheduledStopPoint?.values
            ?? decoded.ServiceDelivery?.DataObjectDelivery?.dataObjects?.ScheduledStopPoint?.values
            ?? []

        return stopPoints.compactMap { point in
            let id = point.id.value.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !id.isEmpty else { return nil }
            return TransitStopInfo(
                stopId: id,
                name: point.Name ?? "Stop \(id)",
                latitude: point.Location?.Latitude?.value,
                longitude: point.Location?.Longitude?.value
            )
        }
    }

    private static func parseISO8601(_ raw: String) -> Date? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let fractional = try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(trimmed) {
            return fractional
        }
        return try? Date.ISO8601FormatStyle(includingFractionalSeconds: false).parse(trimmed)
    }
}

private struct SIRIStopMonitoringEnvelope: Decodable {
    let ServiceDelivery: SIRIServiceDelivery?
}

private struct SIRIServiceDelivery: Decodable {
    let StopMonitoringDelivery: SingleOrArray<SIRIStopMonitoringDelivery>?
}

private struct SIRIStopMonitoringDelivery: Decodable {
    let MonitoredStopVisit: SingleOrArray<SIRIMonitoredStopVisit>?
}

private struct SIRIMonitoredStopVisit: Decodable {
    let MonitoringRef: FlexibleString?
    let MonitoredVehicleJourney: SIRIMonitoredVehicleJourney?
}

private struct SIRIMonitoredVehicleJourney: Decodable {
    let LineRef: FlexibleString?
    let PublishedLineName: FlexibleString?
    let DirectionRef: FlexibleString?
    let DestinationName: FlexibleString?
    let VehicleRef: FlexibleString?
    let MonitoredCall: SIRIMonitoredCall?
}

private struct SIRIMonitoredCall: Decodable {
    let StopPointRef: FlexibleString?
    let StopPointName: FlexibleString?
    let AimedArrivalTime: String?
    let ExpectedArrivalTime: String?
    let AimedDepartureTime: String?
    let ExpectedDepartureTime: String?
}

private struct FiveElevenLineDTO: Decodable {
    let Id: FlexibleString?
    let PublicCode: FlexibleString?
    let Name: String?
}

private struct FiveElevenStopsEnvelope: Decodable {
    let Contents: FiveElevenStopsContents?
    let ServiceDelivery: FiveElevenServiceDeliveryStops?
}

private struct FiveElevenServiceDeliveryStops: Decodable {
    let DataObjectDelivery: FiveElevenStopsContents?
}

private struct FiveElevenStopsContents: Decodable {
    let dataObjects: FiveElevenDataObjects?
}

private struct FiveElevenDataObjects: Decodable {
    let ScheduledStopPoint: SingleOrArray<FiveElevenStopPointDTO>?
}

private struct FiveElevenStopPointDTO: Decodable {
    let id: FlexibleString
    let Name: String?
    let Location: FiveElevenLocationDTO?
}

private struct FiveElevenLocationDTO: Decodable {
    let Latitude: FlexibleDouble?
    let Longitude: FlexibleDouble?
}

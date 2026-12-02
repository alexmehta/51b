import Foundation

public struct BusPrediction: Identifiable, Hashable, Sendable {
    public let id: String
    public let stopId: String
    public let stopName: String
    public let route: String
    public let direction: String
    public let destination: String
    public let minutes: Int
    public let isDue: Bool
    public let isDelayed: Bool
    public let predictedTime: Date?
    public let vehicleId: String?
    public let fetchedAt: Date

    public init(
        id: String,
        stopId: String,
        stopName: String,
        route: String,
        direction: String,
        destination: String,
        minutes: Int,
        isDue: Bool,
        isDelayed: Bool,
        predictedTime: Date? = nil,
        vehicleId: String? = nil,
        fetchedAt: Date = Date()
    ) {
        self.id = id
        self.stopId = stopId
        self.stopName = stopName
        self.route = route
        self.direction = direction
        self.destination = destination
        self.minutes = minutes
        self.isDue = isDue
        self.isDelayed = isDelayed
        self.predictedTime = predictedTime
        self.vehicleId = vehicleId
        self.fetchedAt = fetchedAt
    }

    public var shortCountdownText: String {
        (isDue || minutes == 0) ? "DUE" : "\(minutes)m"
    }

    public func projected(at now: Date) -> BusPrediction? {
        let elapsed = max(0, now.timeIntervalSince(fetchedAt))
        if elapsed >= TimeInterval(minutes * 60 + 90) {
            return nil
        }
        let elapsedMinutes = Int(floor(elapsed / 60))
        let remaining = max(0, minutes - elapsedMinutes)
        return BusPrediction(
            id: id,
            stopId: stopId,
            stopName: stopName,
            route: route,
            direction: direction,
            destination: destination,
            minutes: remaining,
            isDue: remaining == 0 || (isDue && elapsedMinutes == 0),
            isDelayed: isDelayed,
            predictedTime: predictedTime,
            vehicleId: vehicleId,
            fetchedAt: fetchedAt
        )
    }
}

public struct StopArrivalSnapshot: Identifiable, Hashable, Sendable {
    public let stop: TrackedStop
    public let predictions: [BusPrediction]
    public let lastUpdated: Date?
    public let errorMessage: String?

    public var id: UUID { stop.id }

    public init(
        stop: TrackedStop,
        predictions: [BusPrediction],
        lastUpdated: Date? = nil,
        errorMessage: String? = nil
    ) {
        self.stop = stop
        self.predictions = predictions
        self.lastUpdated = lastUpdated
        self.errorMessage = errorMessage
    }

    public func projected(at now: Date) -> StopArrivalSnapshot {
        StopArrivalSnapshot(
            stop: stop,
            predictions: predictions.compactMap { $0.projected(at: now) },
            lastUpdated: lastUpdated,
            errorMessage: errorMessage
        )
    }
}

public struct TransitRoute: Identifiable, Hashable, Sendable {
    public var id: String { routeId }
    public let routeId: String
    public let name: String
    public let description: String

    public init(routeId: String, name: String, description: String = "") {
        self.routeId = routeId
        self.name = name
        self.description = description
    }
}

public struct RouteDirection: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String

    public init(id: String, name: String) {
        self.id = id
        self.name = name
    }
}

public struct TransitStopInfo: Identifiable, Hashable, Sendable {
    public var id: String { stopId }
    public let stopId: String
    public let name: String
    public let latitude: Double?
    public let longitude: Double?

    public init(stopId: String, name: String, latitude: Double? = nil, longitude: Double? = nil) {
        self.stopId = stopId
        self.name = name
        self.latitude = latitude
        self.longitude = longitude
    }
}

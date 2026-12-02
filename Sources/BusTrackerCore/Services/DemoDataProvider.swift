import Foundation

public enum DemoDataProvider {
    public static func generateSnapshots(for stops: [TrackedStop], now: Date = Date()) -> [StopArrivalSnapshot] {
        let phase = Int(now.timeIntervalSince1970 / 30) % 5
        return stops.enumerated().map { index, stop in
            let sampleStopId = stop.trimmedStopId.isEmpty ? (index == 0 ? "55990" : "55991") : stop.trimmedStopId
            let routes = stop.routes.isEmpty ? ["51B", "27", "22"] : stop.routes
            let baseOffsets = index.isMultiple(of: 2) ? [3, 8, 15, 23] : [6, 12, 19, 28]
            let dest = index.isMultiple(of: 2) ? "Berkeley Marina" : "Rockridge BART"
            let dir = index.isMultiple(of: 2) ? "Northbound" : "Southbound"

            let predictions: [BusPrediction] = baseOffsets.enumerated().map { offsetIdx, base in
                let minutes = max(0, base - (phase % 3))
                let route = routes[offsetIdx % routes.count]
                let arrival = now.addingTimeInterval(TimeInterval(minutes * 60))
                return BusPrediction(
                    id: "demo-\(stop.id.uuidString)-\(offsetIdx)",
                    stopId: sampleStopId,
                    stopName: stop.effectiveLabel,
                    route: route,
                    direction: dir,
                    destination: dest,
                    minutes: minutes,
                    isDue: minutes == 0,
                    isDelayed: false,
                    predictedTime: arrival,
                    vehicleId: "D\(100 + offsetIdx)",
                    fetchedAt: now
                )
            }

            return StopArrivalSnapshot(
                stop: stop,
                predictions: predictions,
                lastUpdated: now,
                errorMessage: nil
            )
        }
    }
}

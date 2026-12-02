@testable import BusTrackerCore
import XCTest

final class UrgencyAndFormattingTests: XCTestCase {
    func testUrgencyEvaluatorThresholds() {
        let disabled = UrgencyConfig(isEnabled: false, urgentMinutes: 5, soonMinutes: 10, tooCloseMinutes: 2)
        XCTAssertEqual(UrgencyEvaluator.evaluate(minutes: 1, config: disabled), .normal)

        let config = UrgencyConfig(isEnabled: true, urgentMinutes: 5, soonMinutes: 10, tooCloseMinutes: 2)
        XCTAssertEqual(UrgencyEvaluator.evaluate(minutes: 1, config: config), .tooClose)
        XCTAssertEqual(UrgencyEvaluator.evaluate(minutes: 2, config: config), .urgent)
        XCTAssertEqual(UrgencyEvaluator.evaluate(minutes: 5, config: config), .urgent)
        XCTAssertEqual(UrgencyEvaluator.evaluate(minutes: 6, config: config), .soon)
        XCTAssertEqual(UrgencyEvaluator.evaluate(minutes: 10, config: config), .soon)
        XCTAssertEqual(UrgencyEvaluator.evaluate(minutes: 11, config: config), .calm)
    }

    func testTrackedStopRouteParsingAndMatching() {
        let parsed = TrackedStop.parseRouteInput("51b, 27  22, 51B; 6")
        XCTAssertEqual(parsed, ["51B", "27", "22", "6"])

        let multi = TrackedStop(stopId: "51188", label: "North", routes: ["51B", "27"])
        XCTAssertTrue(multi.tracksMultipleRoutes)
        XCTAssertTrue(multi.matches(route: "51b"))
        XCTAssertTrue(multi.matches(route: "27"))
        XCTAssertFalse(multi.matches(route: "22"))

        let all = TrackedStop(stopId: "51188", label: "North", routes: [])
        XCTAssertTrue(all.tracksMultipleRoutes)
        XCTAssertTrue(all.matches(route: "99"))

        let single = TrackedStop(stopId: "51188", label: "North", routes: ["51B"])
        XCTAssertFalse(single.tracksMultipleRoutes)
    }

    func testCountdownFormatterMenuBarSummary() {
        let stopA = TrackedStop(stopId: "51188", label: "Marina", symbol: "↑", routes: ["51B"])
        let stopB = TrackedStop(stopId: "55991", label: "Rockridge", symbol: "↓", routes: ["51B", "27", "22"])

        let snapA = StopArrivalSnapshot(
            stop: stopA,
            predictions: [
                BusPrediction(
                    id: "1", stopId: "51188", stopName: "A", route: "51B",
                    direction: "N", destination: "Marina", minutes: 4, isDue: false, isDelayed: false
                ),
                BusPrediction(
                    id: "2", stopId: "51188", stopName: "A", route: "51B",
                    direction: "N", destination: "Marina", minutes: 12, isDue: false, isDelayed: false
                )
            ]
        )
        let snapB = StopArrivalSnapshot(
            stop: stopB,
            predictions: [
                BusPrediction(
                    id: "3", stopId: "55991", stopName: "B", route: "27",
                    direction: "S", destination: "Emeryville", minutes: 0, isDue: true, isDelayed: false
                )
            ]
        )

        XCTAssertEqual(
            CountdownFormatter.menuBarSummary(snapshots: [snapA, snapB], mode: .standard),
            "Marina 4m · Rockridge 27 DUE"
        )
        XCTAssertEqual(
            CountdownFormatter.menuBarSummary(snapshots: [snapA, snapB], mode: .minimal),
            "↑ 4m · ↓ 27 DUE"
        )
        XCTAssertEqual(
            CountdownFormatter.menuBarSummary(snapshots: [snapA, snapB], mode: .expanded),
            "Marina 51B 4m,51B 12m · Rockridge 27 DUE"
        )

        let demoStop = TrackedStop(stopId: "", label: "Direction 1", symbol: "↑", routes: ["51B"])
        let demoSnap = StopArrivalSnapshot(
            stop: demoStop,
            predictions: [
                BusPrediction(
                    id: "d1", stopId: "55990", stopName: "Demo", route: "51B",
                    direction: "N", destination: "Marina", minutes: 3, isDue: false, isDelayed: false
                )
            ]
        )
        XCTAssertEqual(
            CountdownFormatter.menuBarSummary(snapshots: [demoSnap], mode: .minimal),
            "↑ 3m"
        )
    }

    func testSettingsPersistenceRoundTripAndEnforceVisibleSurface() {
        let suiteName = "BusTracker51B.Tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let persistence = SettingsPersistence(defaults: defaults, key: "testSettings")
        var settings = AppSettings(
            dataSource: .fiveEleven,
            acTransitToken: "tokenA",
            fiveElevenToken: "tokenB",
            fiveElevenOperatorId: "ac",
            useDemoData: true,
            stops: [
                TrackedStop(stopId: " 51188 ", label: "Marina", symbol: "↑", routes: ["51b", "27", "51B"])
            ],
            pollIntervalSeconds: 5,
            showCornerWidget: false,
            showMenuBarLiveTimes: false,
            showMenuBarIconWhenTimesHidden: false,
            displayMode: .expanded,
            corner: .bottomLeft,
            windowLayer: .desktop,
            widgetSize: .large,
            widgetOpacity: 0.1,
            edgeInset: 100
        )

        persistence.save(settings)
        let loaded = persistence.load()

        XCTAssertEqual(loaded.dataSource, .fiveEleven)
        XCTAssertEqual(loaded.fiveElevenOperatorId, "AC")
        XCTAssertEqual(loaded.pollIntervalSeconds, 15)
        XCTAssertEqual(loaded.widgetOpacity, 0.35, accuracy: 0.001)
        XCTAssertEqual(loaded.edgeInset, 48, accuracy: 0.001)
        XCTAssertEqual(loaded.stops.first?.stopId, "51188")
        XCTAssertEqual(loaded.stops.first?.routes, ["51B", "27"])
        XCTAssertTrue(loaded.showMenuBarIconWhenTimesHidden)

        settings = persistence.reset()
        XCTAssertEqual(settings.dataSource, .acTransit)
        XCTAssertEqual(settings.stops.count, 2)
    }

    func testLocalCountdownProjectionBetweenPolls() throws {
        let pollTime = Date(timeIntervalSince1970: 1_700_000_000)
        let stop = TrackedStop(stopId: "52223", label: "Berkeley Marina", symbol: "↑", routes: ["51B"])
        let prediction = BusPrediction(
            id: "pred-1",
            stopId: "52223",
            stopName: "College Av & Haste St",
            route: "51B",
            direction: "To Berkeley Marina / Berk Amtrak",
            destination: "Berkeley Marina",
            minutes: 7,
            isDue: false,
            isDelayed: false,
            predictedTime: pollTime.addingTimeInterval(7 * 60),
            vehicleId: "7049",
            fetchedAt: pollTime
        )
        let snapshot = StopArrivalSnapshot(stop: stop, predictions: [prediction], lastUpdated: pollTime)

        let atStart = try XCTUnwrap(snapshot.projected(at: pollTime).predictions.first)
        XCTAssertEqual(atStart.minutes, 7)
        XCTAssertFalse(atStart.isDue)
        XCTAssertEqual(UrgencyEvaluator.evaluate(minutes: atStart.minutes, config: UrgencyConfig()), .soon)

        let afterOneMin = try XCTUnwrap(snapshot.projected(at: pollTime.addingTimeInterval(60)).predictions.first)
        XCTAssertEqual(afterOneMin.minutes, 6)

        let afterTwoMins = try XCTUnwrap(snapshot.projected(at: pollTime.addingTimeInterval(125)).predictions.first)
        XCTAssertEqual(afterTwoMins.minutes, 5)
        XCTAssertEqual(UrgencyEvaluator.evaluate(minutes: afterTwoMins.minutes, config: UrgencyConfig()), .urgent)

        let atArrival = try XCTUnwrap(snapshot.projected(at: pollTime.addingTimeInterval(7 * 60)).predictions.first)
        XCTAssertEqual(atArrival.minutes, 0)
        XCTAssertTrue(atArrival.isDue)
        XCTAssertEqual(atArrival.shortCountdownText, "DUE")

        let afterDeparted = snapshot.projected(at: pollTime.addingTimeInterval(7 * 60 + 90))
        XCTAssertTrue(afterDeparted.predictions.isEmpty)
    }

    func testInferredSymbolForDirections() {
        XCTAssertEqual(TrackedStop.inferredSymbol(forDirection: "To Berkeley Marina / Berk Amtrak"), "↑")
        XCTAssertEqual(TrackedStop.inferredSymbol(forDirection: "Northbound"), "↑")
        XCTAssertEqual(TrackedStop.inferredSymbol(forDirection: "To Rockridge BART"), "↓")
        XCTAssertEqual(TrackedStop.inferredSymbol(forDirection: "Southbound"), "↓")
        XCTAssertEqual(TrackedStop.inferredSymbol(forDirection: "Eastbound"), "→")
        XCTAssertEqual(TrackedStop.inferredSymbol(forDirection: "Westbound"), "←")
        XCTAssertNil(TrackedStop.inferredSymbol(forDirection: "Loop"))
    }
}

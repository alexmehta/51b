@testable import BusTrackerCore
import XCTest

final class ACTransitClientTests: XCTestCase {
    func testParsePredictionsMixedDueNumericDelayedAndIntTypes() throws {
        let json = """
        {
          "bustime-response": {
            "prd": [
              {
                "stpnm": "College Av & Rockridge BART",
                "stpid": 51188,
                "vid": 7049,
                "rt": "51B",
                "rtdir": "To Berkeley Marina / Berk Amtrak",
                "des": "Berkeley Marina",
                "prdtm": "20261201 23:05",
                "prdctdn": "DUE",
                "dly": false
              },
              {
                "stpnm": "College Av & Ashby Av",
                "stpid": "55991",
                "vid": "7055",
                "rt": 27,
                "rtdir": "To Emeryville",
                "des": "Emeryville",
                "prdtm": "20261201 23:12",
                "prdctdn": "7",
                "dly": "true"
              },
              {
                "stpnm": "College Av & Ashby Av",
                "stpid": "55991",
                "vid": "7056",
                "rt": "51B",
                "rtdir": "To Rockridge BART",
                "des": "Rockridge BART",
                "prdtm": "20261201 23:18",
                "prdctdn": "DLY",
                "dly": false
              }
            ],
            "error": [
              { "msg": "No arrival times" }
            ]
          }
        }
        """

        let cal = Calendar(identifier: .gregorian)
        var comps = DateComponents(year: 2026, month: 12, day: 1, hour: 23, minute: 4)
        comps.timeZone = TimeZone(identifier: "America/Los_Angeles")
        let now = try XCTUnwrap(cal.date(from: comps))

        let result = try ACTransitClient.parsePredictions(data: Data(json.utf8), now: now)
        XCTAssertEqual(result.keys.count, 2)

        let stop1 = try XCTUnwrap(result["51188"])
        XCTAssertEqual(stop1.count, 1)
        XCTAssertEqual(stop1[0].route, "51B")
        XCTAssertEqual(stop1[0].minutes, 0)
        XCTAssertTrue(stop1[0].isDue)
        XCTAssertEqual(stop1[0].shortCountdownText, "DUE")

        let stop2 = try XCTUnwrap(result["55991"])
        XCTAssertEqual(stop2.count, 2)
        XCTAssertEqual(stop2[0].route, "27")
        XCTAssertEqual(stop2[0].minutes, 7)
        XCTAssertTrue(stop2[0].isDelayed)
        XCTAssertEqual(stop2[0].shortCountdownText, "7m")

        XCTAssertEqual(stop2[1].route, "51B")
        XCTAssertEqual(stop2[1].minutes, 14)
        XCTAssertTrue(stop2[1].isDelayed)
    }

    func testParsePredictionsThrowsOnInvalidToken() {
        let json = """
        {
          "bustime-response": {
            "error": [
              { "msg": "Invalid API access key supplied for request" }
            ]
          }
        }
        """

        XCTAssertThrowsError(try ACTransitClient.parsePredictions(data: Data(json.utf8))) { error in
            guard case TransitAPIError.invalidToken(.acTransit, _) = error else {
                XCTFail("Expected invalidToken error, got \(error)")
                return
            }
        }
    }

    func testParseRoutesNaturalSort() throws {
        let json = """
        [
          { "RouteId": "51B", "Name": "51B", "Description": "University - College" },
          { "RouteId": "6", "Name": "6", "Description": "Berkeley - Oakland" },
          { "RouteId": "27", "Name": "27", "Description": "Emeryville" },
          { "RouteId": "22", "Name": "22", "Description": "San Pablo" }
        ]
        """

        let routes = try ACTransitClient.parseRoutes(data: Data(json.utf8))
        XCTAssertEqual(routes.map(\.routeId), ["6", "22", "27", "51B"])
    }

    func testParseDirectionsBothFormats() throws {
        let realtimeJSON = """
        {
          "bustime-response": {
            "directions": [
              { "id": "To Berkeley Marina / Berk Amtrak", "name": "To Berkeley Marina / Berk Amtrak" },
              { "id": "To Rockridge BART", "name": "To Rockridge BART" }
            ]
          }
        }
        """
        let realtimeDirs = try ACTransitClient.parseDirections(data: Data(realtimeJSON.utf8))
        XCTAssertEqual(realtimeDirs.count, 2)
        XCTAssertEqual(realtimeDirs[0].name, "To Berkeley Marina / Berk Amtrak")

        let restJSON = """
        ["Northbound", "Southbound"]
        """
        let restDirs = try ACTransitClient.parseDirections(data: Data(restJSON.utf8))
        XCTAssertEqual(restDirs.map(\.id), ["Northbound", "Southbound"])
    }

    func testParseStopsAllThreeFormats() throws {
        let realtimeJSON = """
        {
          "bustime-response": {
            "stops": [
              { "stpid": "51508", "stpnm": "College Av & Alcatraz Av", "lat": 37.8509, "lon": -122.2525 }
            ]
          }
        }
        """
        let realtimeStops = try ACTransitClient.parseStops(data: Data(realtimeJSON.utf8))
        XCTAssertEqual(realtimeStops.map(\.stopId), ["51508"])

        let flatRestJSON = """
        [
          { "StopId": 51188, "Name": "College Av & Rockridge BART", "Latitude": 37.8445, "Longitude": -122.2516 }
        ]
        """
        let flatStops = try ACTransitClient.parseStops(data: Data(flatRestJSON.utf8))
        XCTAssertEqual(flatStops.map(\.stopId), ["51188"])

        let groupedRestJSON = """
        [
          {
            "Direction": "Northbound",
            "Destination": "To Berkeley Marina",
            "Stops": [
              { "StopId": 51188, "Name": "College Av & Rockridge BART", "Latitude": 37.8445, "Longitude": -122.2516 },
              { "StopId": 50955, "Name": "College Av & Chabot Rd", "Latitude": 37.8470, "Longitude": -122.2519 }
            ]
          },
          {
            "Direction": "Southbound",
            "Destination": "To Rockridge BART",
            "Stops": [
              { "StopId": 51188, "Name": "College Av & Rockridge BART", "Latitude": 37.8445, "Longitude": -122.2516 }
            ]
          }
        ]
        """
        let groupedStops = try ACTransitClient.parseStops(data: Data(groupedRestJSON.utf8))
        XCTAssertEqual(groupedStops.map(\.stopId), ["51188", "50955"])
    }
}

@testable import BusTrackerCore
import XCTest

final class FiveElevenClientTests: XCTestCase {
    func testParseStopMonitoringStripsBOMAndPrefersLineRef() throws {
        let now = ISO8601DateFormatter().date(from: "2026-12-02T07:05:00Z")!

        let json = """
        {
          "ServiceDelivery": {
            "StopMonitoringDelivery": {
              "MonitoredStopVisit": [
                {
                  "MonitoringRef": "51188",
                  "MonitoredVehicleJourney": {
                    "LineRef": "51B",
                    "DirectionRef": "S",
                    "PublishedLineName": "University - College - Rockridge",
                    "DestinationName": "Rockridge BART",
                    "VehicleRef": "7049",
                    "MonitoredCall": {
                      "StopPointRef": "51188",
                      "StopPointName": "College Av & Rockridge BART",
                      "ExpectedArrivalTime": "2026-12-02T07:05:40Z"
                    }
                  }
                },
                {
                  "MonitoringRef": "51188",
                  "MonitoredVehicleJourney": {
                    "LineRef": "",
                    "PublishedLineName": "27",
                    "DirectionRef": "N",
                    "MonitoredCall": {
                      "StopPointRef": "51188",
                      "ExpectedDepartureTime": "2026-12-02T07:13:15Z"
                    }
                  }
                },
                {
                  "MonitoringRef": "51188",
                  "MonitoredVehicleJourney": {
                    "LineRef": "51B",
                    "MonitoredCall": {
                      "StopPointRef": "51188",
                      "AimedArrivalTime": "2026-12-02T07:01:00Z"
                    }
                  }
                }
              ]
            }
          }
        }
        """

        var bomData = Data([0xEF, 0xBB, 0xBF])
        bomData.append(Data(json.utf8))

        let predictions = try FiveElevenClient.parseStopMonitoring(
            data: bomData,
            requestedStopId: "51188",
            now: now
        )

        XCTAssertEqual(predictions.count, 2)
        XCTAssertEqual(predictions[0].route, "51B")
        XCTAssertEqual(predictions[0].minutes, 0)
        XCTAssertTrue(predictions[0].isDue)
        XCTAssertEqual(predictions[0].destination, "Rockridge BART")

        XCTAssertEqual(predictions[1].route, "27")
        XCTAssertEqual(predictions[1].minutes, 8)
        XCTAssertFalse(predictions[1].isDue)
    }

    func testParseStopMonitoringSingleObjectDeliveryAndVisit() throws {
        let now = ISO8601DateFormatter().date(from: "2026-12-02T07:00:00Z")!
        let json = """
        {
          "ServiceDelivery": {
            "StopMonitoringDelivery": {
              "MonitoredStopVisit": {
                "MonitoringRef": "55990",
                "MonitoredVehicleJourney": {
                  "LineRef": "22",
                  "DirectionRef": "W",
                  "MonitoredCall": {
                    "StopPointRef": "55990",
                    "AimedArrivalTime": "2026-12-02T07:11:30.000Z"
                  }
                }
              }
            }
          }
        }
        """

        let predictions = try FiveElevenClient.parseStopMonitoring(
            data: Data(json.utf8),
            requestedStopId: "55990",
            now: now
        )

        XCTAssertEqual(predictions.count, 1)
        XCTAssertEqual(predictions[0].route, "22")
        XCTAssertEqual(predictions[0].minutes, 11)
        XCTAssertEqual(predictions[0].stopId, "55990")
    }

    func testParseStopsBothEnvelopesAndLines() throws {
        let contentsJSON = """
        {
          "Contents": {
            "dataObjects": {
              "ScheduledStopPoint": [
                {
                  "id": "52437",
                  "Name": "103rd Avenue",
                  "Location": { "Longitude": "-122.167757", "Latitude": "37.740639" }
                }
              ]
            }
          }
        }
        """
        let contentsStops = try FiveElevenClient.parseStops(data: Data(contentsJSON.utf8))
        XCTAssertEqual(contentsStops.count, 1)
        XCTAssertEqual(contentsStops[0].stopId, "52437")
        XCTAssertEqual(contentsStops[0].latitude ?? 0, 37.740639, accuracy: 0.0001)

        let siriJSON = """
        {
          "ServiceDelivery": {
            "DataObjectDelivery": {
              "dataObjects": {
                "ScheduledStopPoint": {
                  "id": "51188",
                  "Name": "College Av & Rockridge BART",
                  "Location": { "Longitude": -122.2516, "Latitude": 37.8445 }
                }
              }
            }
          }
        }
        """
        let siriStops = try FiveElevenClient.parseStops(data: Data(siriJSON.utf8))
        XCTAssertEqual(siriStops.map(\.stopId), ["51188"])

        let linesJSON = """
        [
          { "Id": "51B", "Name": "University - College - Rockridge" },
          { "Id": "6", "Name": "Berkeley - Telegraph - Oakland" }
        ]
        """
        let lines = try FiveElevenClient.parseLines(data: Data(linesJSON.utf8))
        XCTAssertEqual(lines.map(\.routeId), ["6", "51B"])
    }
}

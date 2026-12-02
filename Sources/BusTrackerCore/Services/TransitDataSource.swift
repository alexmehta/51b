import Foundation

public enum TransitAPIError: LocalizedError, Equatable, Sendable {
    case missingToken(DataSourceType)
    case invalidToken(DataSourceType, String)
    case rateLimited(DataSourceType)
    case httpError(Int, String)
    case decodingFailed(String)
    case networkError(String)
    case noStopsConfigured

    public var errorDescription: String? {
        switch self {
        case .missingToken(let source):
            return "API token missing for \(source.shortName). Open Settings to add your token."
        case .invalidToken(let source, let detail):
            let suffix = detail.isEmpty ? "" : " (\(detail))"
            return "Invalid or unauthorized \(source.shortName) API token\(suffix)."
        case .rateLimited(let source):
            return "\(source.shortName) API rate limit reached. Increase the poll interval in Settings."
        case .httpError(let status, let message):
            let suffix = message.isEmpty ? "" : ": \(message)"
            return "HTTP \(status)\(suffix)"
        case .decodingFailed(let detail):
            return "Failed to decode transit response: \(detail)"
        case .networkError(let detail):
            return "Network error: \(detail)"
        case .noStopsConfigured:
            return "No active bus stops configured."
        }
    }
}

public protocol TransitDataSource: Sendable {
    func fetchPredictions(for stops: [TrackedStop], token: String) async throws -> [String: [BusPrediction]]
    func fetchRoutes(token: String) async throws -> [TransitRoute]
    func fetchDirections(for route: String, token: String) async throws -> [RouteDirection]
    func fetchStops(route: String?, direction: String?, token: String) async throws -> [TransitStopInfo]
    func testConnection(token: String) async throws
}

public enum TransitJSONHelper {
    public static func stripUTF8BOM(_ data: Data) -> Data {
        let bom: [UInt8] = [0xEF, 0xBB, 0xBF]
        if data.count >= 3 && Array(data.prefix(3)) == bom {
            return data.dropFirst(3)
        }
        return data
    }

    static func performGET(
        url: URL,
        source: DataSourceType,
        session: URLSession
    ) async throws -> Data {
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 15
        if source == .acTransit {
            request.setValue("application/json", forHTTPHeaderField: "Accept")
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw TransitAPIError.networkError(error.localizedDescription)
        }

        guard let http = response as? HTTPURLResponse else {
            throw TransitAPIError.networkError("Invalid HTTP response")
        }

        let bodyPreview = String(data: stripUTF8BOM(data.prefix(240)), encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        switch http.statusCode {
        case 200 ... 299:
            return stripUTF8BOM(data)
        case 401, 403:
            throw TransitAPIError.invalidToken(source, bodyPreview)
        case 429:
            throw TransitAPIError.rateLimited(source)
        default:
            throw TransitAPIError.httpError(http.statusCode, bodyPreview)
        }
    }
}

struct SingleOrArray<T: Decodable>: Decodable {
    let values: [T]

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            values = []
        } else if let array = try? container.decode([T].self) {
            values = array
        } else if let single = try? container.decode(T.self) {
            values = [single]
        } else {
            throw DecodingError.typeMismatch(
                [T].self,
                DecodingError.Context(codingPath: decoder.codingPath, debugDescription: "Expected single value or array")
            )
        }
    }
}

struct FlexibleString: Decodable {
    let value: String

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let str = try? container.decode(String.self) {
            value = str
        } else if let intVal = try? container.decode(Int.self) {
            value = String(intVal)
        } else if let doubleVal = try? container.decode(Double.self) {
            value = String(doubleVal)
        } else if let arrayVal = try? container.decode([String].self), let first = arrayVal.first {
            value = first
        } else {
            throw DecodingError.typeMismatch(
                String.self,
                DecodingError.Context(codingPath: decoder.codingPath, debugDescription: "Expected string-convertible value")
            )
        }
    }
}

struct FlexibleBool: Decodable {
    let value: Bool

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let boolVal = try? container.decode(Bool.self) {
            value = boolVal
        } else if let intVal = try? container.decode(Int.self) {
            value = intVal != 0
        } else if let strVal = try? container.decode(String.self) {
            let normalized = strVal.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            value = normalized == "true" || normalized == "1" || normalized == "yes"
        } else {
            value = false
        }
    }
}

struct FlexibleDouble: Decodable {
    let value: Double

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let doubleVal = try? container.decode(Double.self) {
            value = doubleVal
        } else if let intVal = try? container.decode(Int.self) {
            value = Double(intVal)
        } else if let strVal = try? container.decode(String.self),
                  let parsed = Double(strVal.trimmingCharacters(in: .whitespacesAndNewlines)) {
            value = parsed
        } else {
            throw DecodingError.typeMismatch(
                Double.self,
                DecodingError.Context(codingPath: decoder.codingPath, debugDescription: "Expected numeric value")
            )
        }
    }
}

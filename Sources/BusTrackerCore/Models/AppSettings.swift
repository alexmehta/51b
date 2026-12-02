import Foundation

public enum DataSourceType: String, CaseIterable, Codable, Sendable, Identifiable {
    case acTransit
    case fiveEleven

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .acTransit:
            return "AC Transit Official API"
        case .fiveEleven:
            return "511.org SF Bay API"
        }
    }

    public var shortName: String {
        switch self {
        case .acTransit:
            return "AC Transit"
        case .fiveEleven:
            return "511.org"
        }
    }
}

public enum DisplayMode: String, CaseIterable, Codable, Sendable, Identifiable {
    case standard
    case minimal
    case expanded

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .standard:
            return "Standard"
        case .minimal:
            return "Minimal"
        case .expanded:
            return "Expanded"
        }
    }
}

public enum ScreenCorner: String, CaseIterable, Codable, Sendable, Identifiable {
    case topLeft
    case topRight
    case bottomLeft
    case bottomRight

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .topLeft:
            return "Top Left"
        case .topRight:
            return "Top Right"
        case .bottomLeft:
            return "Bottom Left"
        case .bottomRight:
            return "Bottom Right"
        }
    }
}

public enum WidgetSize: String, CaseIterable, Codable, Sendable, Identifiable {
    case compact
    case regular
    case large

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .compact:
            return "Compact"
        case .regular:
            return "Regular"
        case .large:
            return "Large"
        }
    }
}

public enum WindowLayerMode: String, CaseIterable, Codable, Sendable, Identifiable {
    case floating
    case desktop

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .floating:
            return "Floating (Always on Top)"
        case .desktop:
            return "Desktop (Behind Windows)"
        }
    }
}

public struct UrgencyConfig: Codable, Hashable, Sendable {
    public var isEnabled: Bool
    public var urgentMinutes: Int
    public var soonMinutes: Int
    public var tooCloseMinutes: Int

    public init(
        isEnabled: Bool = true,
        urgentMinutes: Int = 5,
        soonMinutes: Int = 10,
        tooCloseMinutes: Int = 0
    ) {
        self.isEnabled = isEnabled
        self.urgentMinutes = urgentMinutes
        self.soonMinutes = soonMinutes
        self.tooCloseMinutes = tooCloseMinutes
    }
}

public struct TrackedStop: Identifiable, Codable, Hashable, Sendable {
    public static let availableSymbols = ["↑", "↓", "←", "→", "N", "S", "E", "W"]

    public var id: UUID
    public var stopId: String
    public var label: String
    public var symbol: String
    public var routes: [String]
    public var isEnabled: Bool

    public init(
        id: UUID = UUID(),
        stopId: String = "",
        label: String = "",
        symbol: String = "↑",
        routes: [String] = ["51B"],
        isEnabled: Bool = true
    ) {
        self.id = id
        self.stopId = stopId.trimmingCharacters(in: .whitespacesAndNewlines)
        self.label = label
        self.symbol = symbol.isEmpty ? "↑" : symbol
        self.routes = Self.normalizeRoutes(routes)
        self.isEnabled = isEnabled
    }

    public var tracksMultipleRoutes: Bool {
        routes.isEmpty || routes.count > 1
    }

    public var trimmedStopId: String {
        stopId.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public var effectiveLabel: String {
        let trimmed = label.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            return trimmed
        }
        return trimmedStopId.isEmpty ? "Unconfigured" : "Stop \(trimmedStopId)"
    }

    public func matches(route: String) -> Bool {
        if routes.isEmpty {
            return true
        }
        let target = route.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        return routes.contains { $0.uppercased() == target }
    }

    public static func parseRouteInput(_ raw: String) -> [String] {
        let separators = CharacterSet(charactersIn: ",; \t\n")
        let tokens = raw.components(separatedBy: separators)
        return normalizeRoutes(tokens)
    }

    public static func normalizeRoutes(_ routes: [String]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for route in routes {
            let clean = route.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            guard !clean.isEmpty, seen.insert(clean).inserted else { continue }
            result.append(clean)
        }
        return result
    }

    public static func inferredSymbol(forDirection direction: String) -> String? {
        let lower = direction.lowercased()
        if lower.contains("north") || lower.contains("marina") || lower.contains("amtrak")
            || lower.contains("el cerrito") || lower.contains("richmond") {
            return "↑"
        }
        if lower.contains("south") || lower.contains("rockridge") || lower.contains("oakland")
            || lower.contains("fruitvale") || lower.contains("alameda") {
            return "↓"
        }
        if lower.contains("east") {
            return "→"
        }
        if lower.contains("west") {
            return "←"
        }
        return nil
    }
}

public struct AppSettings: Codable, Hashable, Sendable {
    public var dataSource: DataSourceType
    public var acTransitToken: String
    public var fiveElevenToken: String
    public var fiveElevenOperatorId: String
    public var useDemoData: Bool
    public var stops: [TrackedStop]
    public var pollIntervalSeconds: Int
    public var showCornerWidget: Bool
    public var showMenuBarLiveTimes: Bool
    public var showMenuBarIconWhenTimesHidden: Bool
    public var displayMode: DisplayMode
    public var corner: ScreenCorner
    public var windowLayer: WindowLayerMode
    public var widgetSize: WidgetSize
    public var widgetOpacity: Double
    public var edgeInset: Double
    public var urgency: UrgencyConfig

    public static func defaultStops() -> [TrackedStop] {
        [
            TrackedStop(stopId: "", label: "Direction 1", symbol: "↑", routes: ["51B"], isEnabled: true),
            TrackedStop(stopId: "", label: "Direction 2", symbol: "↓", routes: ["51B"], isEnabled: true)
        ]
    }

    public init(
        dataSource: DataSourceType = .acTransit,
        acTransitToken: String = "",
        fiveElevenToken: String = "",
        fiveElevenOperatorId: String = "AC",
        useDemoData: Bool = false,
        stops: [TrackedStop] = AppSettings.defaultStops(),
        pollIntervalSeconds: Int = 30,
        showCornerWidget: Bool = true,
        showMenuBarLiveTimes: Bool = true,
        showMenuBarIconWhenTimesHidden: Bool = true,
        displayMode: DisplayMode = .standard,
        corner: ScreenCorner = .topRight,
        windowLayer: WindowLayerMode = .floating,
        widgetSize: WidgetSize = .regular,
        widgetOpacity: Double = 0.92,
        edgeInset: Double = 16,
        urgency: UrgencyConfig = UrgencyConfig()
    ) {
        self.dataSource = dataSource
        self.acTransitToken = acTransitToken
        self.fiveElevenToken = fiveElevenToken
        self.fiveElevenOperatorId = fiveElevenOperatorId
        self.useDemoData = useDemoData
        self.stops = stops
        self.pollIntervalSeconds = min(max(pollIntervalSeconds, 15), 300)
        self.showCornerWidget = showCornerWidget
        self.showMenuBarLiveTimes = showMenuBarLiveTimes
        self.showMenuBarIconWhenTimesHidden = showMenuBarIconWhenTimesHidden
        self.displayMode = displayMode
        self.corner = corner
        self.windowLayer = windowLayer
        self.widgetSize = widgetSize
        self.widgetOpacity = min(max(widgetOpacity, 0.35), 1.0)
        self.edgeInset = min(max(edgeInset, 8), 48)
        self.urgency = urgency
        enforceVisibleSurface()
    }

    public var activeToken: String {
        switch dataSource {
        case .acTransit:
            return acTransitToken.trimmingCharacters(in: .whitespacesAndNewlines)
        case .fiveEleven:
            return fiveElevenToken.trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    public mutating func enforceVisibleSurface() {
        if !showCornerWidget && !showMenuBarLiveTimes {
            showMenuBarIconWhenTimesHidden = true
        }
    }

    public mutating func clampValues() {
        pollIntervalSeconds = min(max(pollIntervalSeconds, 15), 300)
        widgetOpacity = min(max(widgetOpacity, 0.35), 1.0)
        edgeInset = min(max(edgeInset, 8), 48)
        urgency.urgentMinutes = max(0, urgency.urgentMinutes)
        urgency.soonMinutes = max(urgency.urgentMinutes, urgency.soonMinutes)
        urgency.tooCloseMinutes = max(0, urgency.tooCloseMinutes)
        let cleanOp = fiveElevenOperatorId.trimmingCharacters(in: .whitespacesAndNewlines)
        fiveElevenOperatorId = cleanOp.isEmpty ? "AC" : cleanOp.uppercased()
        stops = stops.map { stop in
            var updated = stop
            updated.stopId = stop.trimmedStopId
            updated.routes = TrackedStop.normalizeRoutes(stop.routes)
            if updated.symbol.isEmpty {
                updated.symbol = "↑"
            }
            return updated
        }
        enforceVisibleSurface()
    }
}

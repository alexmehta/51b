import Foundation

public enum UrgencyLevel: Hashable, Sendable {
    case normal
    case tooClose
    case urgent
    case soon
    case calm
}

public enum UrgencyEvaluator {
    public static func evaluate(minutes: Int, config: UrgencyConfig) -> UrgencyLevel {
        guard config.isEnabled else {
            return .normal
        }
        if config.tooCloseMinutes > 0 && minutes < config.tooCloseMinutes {
            return .tooClose
        }
        if minutes <= config.urgentMinutes {
            return .urgent
        }
        if minutes <= config.soonMinutes {
            return .soon
        }
        return .calm
    }
}

public enum CountdownFormatter {
    public static func menuBarSummary(snapshots: [StopArrivalSnapshot], mode: DisplayMode) -> String {
        let active = snapshots.filter {
            $0.stop.isEnabled && (!$0.stop.trimmedStopId.isEmpty || !$0.predictions.isEmpty)
        }
        guard !active.isEmpty else {
            return "Setup"
        }

        let parts: [String] = active.map { snapshot in
            let prefix = mode == .minimal ? snapshot.stop.symbol : snapshot.stop.effectiveLabel
            let limit = mode == .expanded ? 2 : 1
            let upcoming = Array(snapshot.predictions.prefix(limit))

            guard !upcoming.isEmpty else {
                return "\(prefix) --"
            }

            let showRoute = snapshot.stop.tracksMultipleRoutes || mode == .expanded
            let times = upcoming.map { formatPredictionChip($0, includeRoute: showRoute) }.joined(separator: ",")
            return "\(prefix) \(times)"
        }

        return parts.joined(separator: " · ")
    }

    public static func formatPredictionChip(_ prediction: BusPrediction, includeRoute: Bool) -> String {
        if includeRoute {
            return "\(prediction.route) \(prediction.shortCountdownText)"
        }
        return prediction.shortCountdownText
    }

    public static func clockTimeString(for date: Date?) -> String {
        guard let date else { return "" }
        let formatter = DateFormatter()
        formatter.dateFormat = "h:mm a"
        return formatter.string(from: date)
    }
}

import Foundation

public final class SettingsPersistence: @unchecked Sendable {
    private let defaults: UserDefaults
    private let key: String

    public init(defaults: UserDefaults = .standard, key: String = "BusTracker51B.AppSettings.v1") {
        self.defaults = defaults
        self.key = key
    }

    public func load() -> AppSettings {
        guard let data = defaults.data(forKey: key),
              var decoded = try? JSONDecoder().decode(AppSettings.self, from: data) else {
            return AppSettings()
        }
        decoded.clampValues()
        return decoded
    }

    public func save(_ settings: AppSettings) {
        var sanitized = settings
        sanitized.clampValues()
        if let data = try? JSONEncoder().encode(sanitized) {
            defaults.set(data, forKey: key)
        }
    }

    public func reset() -> AppSettings {
        defaults.removeObject(forKey: key)
        return AppSettings()
    }
}

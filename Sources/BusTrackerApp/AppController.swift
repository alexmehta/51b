import AppKit
import BusTrackerCore
import Combine
import Foundation

@MainActor
final class AppController: ObservableObject {
    @Published var settings: AppSettings {
        didSet {
            handleSettingsChange(oldValue: oldValue)
        }
    }
    @Published private(set) var snapshots: [StopArrivalSnapshot] = []
    @Published private(set) var isRefreshing: Bool = false
    @Published private(set) var lastRefreshDate: Date?
    @Published private(set) var globalError: String?

    let launchManager = LaunchAtLoginManager()

    private let persistence: SettingsPersistence
    private var hudController: HUDPanelController?
    private var statusBarController: StatusBarController?
    private var settingsWindowController: SettingsWindowController?

    private var pollTask: Task<Void, Never>?
    private var countdownTickTask: Task<Void, Never>?
    private var debounceTask: Task<Void, Never>?
    private var wakeObserver: NSObjectProtocol?
    private var isApplyingSanitizedSettings = false
    private var isPreviewOnly = false
    private var rawSnapshots: [StopArrivalSnapshot] = []

    private var cachedRoutes: [String: [TransitRoute]] = [:]
    private var cachedDirections: [String: [RouteDirection]] = [:]
    private var cachedStops: [String: [TransitStopInfo]] = [:]

    init(persistence: SettingsPersistence = SettingsPersistence()) {
        self.persistence = persistence
        self.settings = persistence.load()
        rebuildEmptySnapshots()
    }

    func applyPreviewState(
        settings: AppSettings,
        snapshots: [StopArrivalSnapshot],
        lastUpdated: Date
    ) {
        isPreviewOnly = true
        self.settings = settings
        self.rawSnapshots = snapshots
        self.snapshots = snapshots
        self.lastRefreshDate = lastUpdated
        self.globalError = nil
        self.isRefreshing = false
    }

    func start() {
        hudController = HUDPanelController(controller: self)
        statusBarController = StatusBarController(controller: self)
        settingsWindowController = SettingsWindowController(controller: self)

        hudController?.apply(settings: settings)
        statusBarController?.update(settings: settings, snapshots: snapshots)

        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.applyProjectedSnapshots(at: Date())
                self?.refreshNow()
            }
        }

        startCountdownTicker()
        restartPollingLoop()
    }

    func refreshNow() {
        restartPollingLoop()
    }

    func openSettings() {
        settingsWindowController?.show()
    }

    func toggleCornerWidget() {
        settings.showCornerWidget.toggle()
        settings.enforceVisibleSurface()
    }

    func setDisplayMode(_ mode: DisplayMode) {
        settings.displayMode = mode
    }

    func setCorner(_ corner: ScreenCorner) {
        settings.corner = corner
    }

    func setWindowLayer(_ layer: WindowLayerMode) {
        settings.windowLayer = layer
    }

    func resetSettings() {
        settings = persistence.reset()
        cachedRoutes.removeAll()
        cachedDirections.removeAll()
        cachedStops.removeAll()
    }

    func quit() {
        pollTask?.cancel()
        countdownTickTask?.cancel()
        debounceTask?.cancel()
        if let wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
        }
        NSApp.terminate(nil)
    }

    func activeDataSource() -> any TransitDataSource {
        switch settings.dataSource {
        case .acTransit:
            return ACTransitClient()
        case .fiveEleven:
            return FiveElevenClient(operatorId: settings.fiveElevenOperatorId)
        }
    }

    func testConnection(
        dataSource: DataSourceType,
        token: String,
        fiveElevenOperatorId: String
    ) async throws {
        let client: any TransitDataSource = switch dataSource {
        case .acTransit:
            ACTransitClient()
        case .fiveEleven:
            FiveElevenClient(operatorId: fiveElevenOperatorId)
        }
        try await client.testConnection(token: token)
    }

    func fetchPickerRoutes(forceRefresh: Bool = false) async throws -> [TransitRoute] {
        let key = "\(settings.dataSource.rawValue)-\(settings.fiveElevenOperatorId)"
        if !forceRefresh, let cached = cachedRoutes[key] {
            return cached
        }
        let routes = try await activeDataSource().fetchRoutes(token: settings.activeToken)
        cachedRoutes[key] = routes
        return routes
    }

    func fetchPickerDirections(route: String, forceRefresh: Bool = false) async throws -> [RouteDirection] {
        let cleanRoute = route.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let key = "\(settings.dataSource.rawValue)-\(cleanRoute)"
        if !forceRefresh, let cached = cachedDirections[key] {
            return cached
        }
        let dirs = try await activeDataSource().fetchDirections(for: cleanRoute, token: settings.activeToken)
        cachedDirections[key] = dirs
        return dirs
    }

    func fetchPickerStops(
        route: String?,
        direction: String?,
        forceRefresh: Bool = false
    ) async throws -> [TransitStopInfo] {
        let key = "\(settings.dataSource.rawValue)-\(settings.fiveElevenOperatorId)-\(route ?? "")-\(direction ?? "")"
        if !forceRefresh, let cached = cachedStops[key] {
            return cached
        }
        let stops = try await activeDataSource().fetchStops(
            route: route,
            direction: direction,
            token: settings.activeToken
        )
        cachedStops[key] = stops
        return stops
    }

    private func handleSettingsChange(oldValue: AppSettings) {
        if !isApplyingSanitizedSettings {
            var sanitized = settings
            sanitized.clampValues()
            if sanitized != settings {
                isApplyingSanitizedSettings = true
                settings = sanitized
                isApplyingSanitizedSettings = false
                return
            }
        }

        if isPreviewOnly {
            return
        }

        persistence.save(settings)
        hudController?.apply(settings: settings)
        statusBarController?.update(settings: settings, snapshots: snapshots)

        if oldValue.stops != settings.stops {
            rebuildEmptySnapshotsIfNeeded(oldStops: oldValue.stops)
        }

        let fetchRelevantChanged =
            oldValue.dataSource != settings.dataSource
            || oldValue.acTransitToken != settings.acTransitToken
            || oldValue.fiveElevenToken != settings.fiveElevenToken
            || oldValue.fiveElevenOperatorId != settings.fiveElevenOperatorId
            || oldValue.useDemoData != settings.useDemoData
            || stopsRequireRefetch(old: oldValue.stops, new: settings.stops)
            || oldValue.pollIntervalSeconds != settings.pollIntervalSeconds

        if fetchRelevantChanged {
            debounceTask?.cancel()
            debounceTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(350))
                guard !Task.isCancelled else { return }
                self?.restartPollingLoop()
            }
        }
    }

    private func stopsRequireRefetch(old: [TrackedStop], new: [TrackedStop]) -> Bool {
        guard old.count == new.count else { return true }
        return zip(old, new).contains { a, b in
            a.id != b.id || a.trimmedStopId != b.trimmedStopId || a.routes != b.routes || a.isEnabled != b.isEnabled
        }
    }

    private func rebuildEmptySnapshotsIfNeeded(oldStops: [TrackedStop]) {
        if oldStops != settings.stops {
            let existingById = Dictionary(uniqueKeysWithValues: rawSnapshots.map { ($0.stop.id, $0) })
            rawSnapshots = settings.stops.filter(\.isEnabled).map { stop in
                if let existing = existingById[stop.id], existing.stop.trimmedStopId == stop.trimmedStopId {
                    return StopArrivalSnapshot(
                        stop: stop,
                        predictions: existing.predictions.filter { stop.matches(route: $0.route) },
                        lastUpdated: existing.lastUpdated,
                        errorMessage: existing.errorMessage
                    )
                }
                return StopArrivalSnapshot(stop: stop, predictions: [])
            }
            applyProjectedSnapshots(at: Date(), forceNotify: true)
        }
    }

    private func rebuildEmptySnapshots() {
        rawSnapshots = settings.stops.filter(\.isEnabled).map {
            StopArrivalSnapshot(stop: $0, predictions: [])
        }
        snapshots = rawSnapshots
    }

    private func startCountdownTicker() {
        countdownTickTask?.cancel()
        countdownTickTask = Task { @MainActor [weak self] in
            while let self, !Task.isCancelled {
                try? await Task.sleep(for: .seconds(5))
                guard !Task.isCancelled else { break }
                self.applyProjectedSnapshots(at: Date())
            }
        }
    }

    private func applyProjectedSnapshots(at now: Date, forceNotify: Bool = false) {
        let projected = rawSnapshots.map { $0.projected(at: now) }
        guard forceNotify || projected != snapshots else { return }
        snapshots = projected
        statusBarController?.update(settings: settings, snapshots: snapshots)
        hudController?.reposition()
    }

    private func restartPollingLoop() {
        pollTask?.cancel()
        pollTask = Task { @MainActor [weak self] in
            while let self, !Task.isCancelled {
                await self.pollOnce()
                let interval = max(15, self.settings.pollIntervalSeconds)
                try? await Task.sleep(for: .seconds(interval))
            }
        }
    }

    private func pollOnce() async {
        let enabledStops = settings.stops.filter(\.isEnabled)
        if settings.useDemoData {
            let now = Date()
            rawSnapshots = DemoDataProvider.generateSnapshots(for: enabledStops, now: now)
            globalError = nil
            lastRefreshDate = now
            applyProjectedSnapshots(at: now, forceNotify: true)
            return
        }

        let configuredStops = enabledStops.filter { !$0.trimmedStopId.isEmpty }
        guard !configuredStops.isEmpty else {
            rawSnapshots = enabledStops.map { StopArrivalSnapshot(stop: $0, predictions: []) }
            globalError = nil
            applyProjectedSnapshots(at: Date(), forceNotify: true)
            return
        }

        let token = settings.activeToken
        guard !token.isEmpty else {
            globalError = TransitAPIError.missingToken(settings.dataSource).localizedDescription
            rawSnapshots = enabledStops.map { StopArrivalSnapshot(stop: $0, predictions: []) }
            applyProjectedSnapshots(at: Date(), forceNotify: true)
            return
        }

        isRefreshing = true
        defer { isRefreshing = false }

        do {
            let fetched = try await activeDataSource().fetchPredictions(for: configuredStops, token: token)
            let now = Date()
            rawSnapshots = enabledStops.map { stop in
                let sid = stop.trimmedStopId
                guard !sid.isEmpty else {
                    return StopArrivalSnapshot(stop: stop, predictions: [])
                }
                let raw = fetched[sid] ?? []
                let filtered = raw.filter { stop.matches(route: $0.route) }
                return StopArrivalSnapshot(stop: stop, predictions: filtered, lastUpdated: now, errorMessage: nil)
            }
            globalError = nil
            lastRefreshDate = now
            applyProjectedSnapshots(at: now, forceNotify: true)
        } catch is CancellationError {
            return
        } catch {
            globalError = error.localizedDescription
            applyProjectedSnapshots(at: Date(), forceNotify: true)
        }
    }
}

import BusTrackerCore
import SwiftUI

enum SettingsTab: Hashable {
    case stops
    case display
    case api
    case general
}

struct SettingsView: View {
    @ObservedObject var controller: AppController
    @State private var selectedTab: SettingsTab

    init(controller: AppController, initialTab: SettingsTab = .stops) {
        self.controller = controller
        _selectedTab = State(initialValue: initialTab)
    }

    var body: some View {
        TabView(selection: $selectedTab) {
            StopsTabView(controller: controller)
                .tabItem { Label("Stops & Routes", systemImage: "mappin.and.ellipse") }
                .tag(SettingsTab.stops)

            DisplayTabView(controller: controller)
                .tabItem { Label("Display", systemImage: "macwindow") }
                .tag(SettingsTab.display)

            APITabView(controller: controller)
                .tabItem { Label("API & Polling", systemImage: "network") }
                .tag(SettingsTab.api)

            GeneralTabView(controller: controller)
                .tabItem { Label("General", systemImage: "gearshape") }
                .tag(SettingsTab.general)
        }
        .padding(14)
        .frame(minWidth: 640, minHeight: 520)
    }
}

private struct StopsTabView: View {
    @ObservedObject var controller: AppController
    @State private var pickerTargetStopId: UUID?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Tracked Bus Stops & Routes")
                        .font(.headline)
                    Text("Configure each stop and list one or more routes (e.g. 51B, 27, 22) or track all routes.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    let nextIdx = controller.settings.stops.count + 1
                    let defaultSymbol = nextIdx.isMultiple(of: 2) ? "↓" : "↑"
                    controller.settings.stops.append(
                        TrackedStop(label: "Direction \(nextIdx)", symbol: defaultSymbol, routes: ["51B"])
                    )
                } label: {
                    Label("Add Stop", systemImage: "plus")
                }
            }

            ScrollView {
                VStack(spacing: 12) {
                    ForEach($controller.settings.stops) { $stop in
                        StopEditorCard(
                            stop: $stop,
                            canDelete: controller.settings.stops.count > 1,
                            onBrowse: {
                                pickerTargetStopId = stop.id
                            },
                            onDelete: {
                                let targetId = stop.id
                                controller.settings.stops.removeAll { $0.id == targetId }
                            },
                            onApplyRoutesToAll: { routes in
                                for idx in controller.settings.stops.indices {
                                    controller.settings.stops[idx].routes = routes
                                }
                            }
                        )
                    }
                }
            }
        }
        .padding(8)
        .sheet(isPresented: Binding(
            get: { pickerTargetStopId != nil },
            set: { if !$0 { pickerTargetStopId = nil } }
        )) {
            if let stopId = pickerTargetStopId,
               let index = controller.settings.stops.firstIndex(where: { $0.id == stopId }) {
                StopPickerSheet(
                    controller: controller,
                    initialRoutes: controller.settings.stops[index].routes,
                    preferredSymbol: controller.settings.stops[index].symbol
                ) { info, pickedRoute, pickedDirection in
                    applyPickedStop(info: info, route: pickedRoute, direction: pickedDirection, at: index)
                }
            }
        }
    }

    private func applyPickedStop(
        info: TransitStopInfo,
        route: String?,
        direction: String?,
        at index: Int
    ) {
        guard controller.settings.stops.indices.contains(index) else { return }
        controller.settings.stops[index].stopId = info.stopId

        let currentLabel = controller.settings.stops[index].label.trimmingCharacters(in: .whitespacesAndNewlines)
        if currentLabel.isEmpty || currentLabel.hasPrefix("Direction ") {
            if let direction, !direction.isEmpty {
                controller.settings.stops[index].label = Self.shortDirectionLabel(from: direction)
            } else {
                controller.settings.stops[index].label = info.name
            }
        }

        if let direction, let inferred = TrackedStop.inferredSymbol(forDirection: direction) {
            controller.settings.stops[index].symbol = inferred
        }

        if let route, !route.isEmpty, !controller.settings.stops[index].routes.isEmpty {
            let merged = TrackedStop.normalizeRoutes(controller.settings.stops[index].routes + [route])
            controller.settings.stops[index].routes = merged
        }
    }

    private static func shortDirectionLabel(from direction: String) -> String {
        let stripped = direction
            .replacingOccurrences(of: "To ", with: "", options: .caseInsensitive)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if let slashIdx = stripped.firstIndex(of: "/") {
            return String(stripped[..<slashIdx]).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return stripped
    }
}

private struct StopEditorCard: View {
    @Binding var stop: TrackedStop
    let canDelete: Bool
    let onBrowse: () -> Void
    let onDelete: () -> Void
    let onApplyRoutesToAll: ([String]) -> Void

    @State private var routeInput: String = ""
    @State private var savedRoutesBeforeAll: [String] = ["51B"]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Toggle("", isOn: $stop.isEnabled)
                    .toggleStyle(.switch)
                    .labelsHidden()
                    .controlSize(.small)

                Picker("", selection: $stop.symbol) {
                    ForEach(TrackedStop.availableSymbols, id: \.self) { sym in
                        Text(sym).tag(sym)
                    }
                }
                .labelsHidden()
                .frame(width: 56)

                TextField("Label (e.g. Marina, Rockridge)", text: $stop.label)
                    .textFieldStyle(.roundedBorder)

                TextField("5-digit Stop ID", text: $stop.stopId)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 120)

                Button("Browse Stops…", action: onBrowse)
                    .controlSize(.small)

                if canDelete {
                    Button(role: .destructive, action: onDelete) {
                        Image(systemName: "trash")
                    }
                    .buttonStyle(.borderless)
                    .help("Remove stop")
                }
            }

            HStack(spacing: 8) {
                Toggle("All routes at stop", isOn: Binding(
                    get: { stop.routes.isEmpty },
                    set: { allRoutes in
                        if allRoutes {
                            if !stop.routes.isEmpty {
                                savedRoutesBeforeAll = stop.routes
                            }
                            stop.routes = []
                        } else {
                            stop.routes = savedRoutesBeforeAll.isEmpty ? ["51B"] : savedRoutesBeforeAll
                        }
                    }
                ))
                .toggleStyle(.checkbox)
                .font(.caption)

                if !stop.routes.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 4) {
                            ForEach(stop.routes, id: \.self) { route in
                                HStack(spacing: 3) {
                                    Text(route)
                                        .font(.caption.weight(.semibold))
                                    Button {
                                        stop.routes.removeAll { $0 == route }
                                    } label: {
                                        Image(systemName: "xmark")
                                            .font(.system(size: 8, weight: .bold))
                                    }
                                    .buttonStyle(.plain)
                                }
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(Color.accentColor.opacity(0.16), in: Capsule())
                            }
                        }
                    }
                }

                Spacer()

                Button("Apply to All Stops") {
                    onApplyRoutesToAll(stop.routes)
                }
                .controlSize(.mini)
                .help("Copy this route list to all configured stops")
            }

            HStack(spacing: 6) {
                TextField("Add routes (e.g. 51B, 27, 22)", text: $routeInput)
                    .textFieldStyle(.roundedBorder)
                    .controlSize(.small)
                    .onSubmit(addRoutes)
                Button("Add", action: addRoutes)
                    .controlSize(.small)
                    .disabled(TrackedStop.parseRouteInput(routeInput).isEmpty)
            }
        }
        .padding(12)
        .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
        )
    }

    private func addRoutes() {
        let parsed = TrackedStop.parseRouteInput(routeInput)
        guard !parsed.isEmpty else { return }
        stop.routes = TrackedStop.normalizeRoutes(stop.routes + parsed)
        routeInput = ""
    }
}

private struct DisplayTabView: View {
    @ObservedObject var controller: AppController

    var body: some View {
        Form {
            Section("Widget Surfaces") {
                Toggle("Show Desktop / Corner Widget", isOn: Binding(
                    get: { controller.settings.showCornerWidget },
                    set: { val in
                        controller.settings.showCornerWidget = val
                        controller.settings.enforceVisibleSurface()
                    }
                ))
                Toggle("Show live times in Menu Bar", isOn: Binding(
                    get: { controller.settings.showMenuBarLiveTimes },
                    set: { val in
                        controller.settings.showMenuBarLiveTimes = val
                        controller.settings.enforceVisibleSurface()
                    }
                ))
                Toggle("Show Menu Bar icon when live times hidden", isOn: $controller.settings.showMenuBarIconWhenTimesHidden)
                    .disabled(!controller.settings.showCornerWidget && !controller.settings.showMenuBarLiveTimes)
            }

            Section("Corner Widget Style & Placement") {
                Picker("Display Mode", selection: $controller.settings.displayMode) {
                    ForEach(DisplayMode.allCases) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
                .pickerStyle(.segmented)

                Text(modeExplanation(controller.settings.displayMode))
                    .font(.caption)
                    .foregroundStyle(.secondary)

                HStack {
                    Text("Corner")
                    Spacer()
                    cornerGrid
                }

                Picker("Window Layer", selection: $controller.settings.windowLayer) {
                    ForEach(WindowLayerMode.allCases) { layer in
                        Text(layer.displayName).tag(layer)
                    }
                }

                Picker("Size", selection: $controller.settings.widgetSize) {
                    ForEach(WidgetSize.allCases) { size in
                        Text(size.displayName).tag(size)
                    }
                }
                .pickerStyle(.segmented)

                HStack {
                    Text("Opacity")
                    Slider(value: $controller.settings.widgetOpacity, in: 0.35...1.0)
                    Text("\(Int(controller.settings.widgetOpacity * 100))%")
                        .monospacedDigit()
                        .frame(width: 44, alignment: .trailing)
                }

                HStack {
                    Text("Edge Inset")
                    Slider(value: $controller.settings.edgeInset, in: 8...48, step: 2)
                    Text("\(Int(controller.settings.edgeInset)) pt")
                        .monospacedDigit()
                        .frame(width: 44, alignment: .trailing)
                }
            }

            Section("Walking-Time & Urgency Colors") {
                Toggle("Color-code arrival times", isOn: $controller.settings.urgency.isEnabled)

                if controller.settings.urgency.isEnabled {
                    Stepper(
                        "Urgent (Red) ≤ \(controller.settings.urgency.urgentMinutes) min",
                        value: $controller.settings.urgency.urgentMinutes,
                        in: 0...30
                    )
                    Stepper(
                        "Leave Soon (Amber) ≤ \(controller.settings.urgency.soonMinutes) min",
                        value: $controller.settings.urgency.soonMinutes,
                        in: controller.settings.urgency.urgentMinutes...60
                    )
                    Stepper(
                        controller.settings.urgency.tooCloseMinutes == 0
                            ? "Too Close / Dim: Off"
                            : "Too Close / Dim < \(controller.settings.urgency.tooCloseMinutes) min",
                        value: $controller.settings.urgency.tooCloseMinutes,
                        in: 0...15
                    )

                    HStack(spacing: 12) {
                        Text("Preview:")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        ForEach([1, 4, 8, 14], id: \.self) { min in
                            let level = UrgencyEvaluator.evaluate(minutes: min, config: controller.settings.urgency)
                            Text("\(min)m")
                                .font(.caption.bold().monospacedDigit())
                                .foregroundStyle(UrgencyStyle.swiftUIColor(for: level))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 4))
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    private var cornerGrid: some View {
        VStack(spacing: 4) {
            HStack(spacing: 4) {
                cornerButton(.topLeft)
                cornerButton(.topRight)
            }
            HStack(spacing: 4) {
                cornerButton(.bottomLeft)
                cornerButton(.bottomRight)
            }
        }
    }

    private func cornerButton(_ corner: ScreenCorner) -> some View {
        let selected = controller.settings.corner == corner
        return Button(corner.displayName) {
            controller.settings.corner = corner
        }
        .buttonStyle(.bordered)
        .tint(selected ? .accentColor : .secondary)
        .controlSize(.small)
        .frame(width: 96)
    }

    private func modeExplanation(_ mode: DisplayMode) -> String {
        switch mode {
        case .standard:
            return "Shows stop labels and next arrival; click widget to inspect the next 3 buses."
        case .minimal:
            return "Ultra-compact direction arrows and minutes only; click widget for details."
        case .expanded:
            return "Always displays the next 3 upcoming arrivals per stop inline."
        }
    }
}

private struct APITabView: View {
    @ObservedObject var controller: AppController
    @State private var revealToken = false
    @State private var isTesting = false
    @State private var testStatusMessage: String?
    @State private var testSucceeded = false

    var body: some View {
        Form {
            Section("Transit Data Source") {
                Picker("API Provider", selection: $controller.settings.dataSource) {
                    Text("AC Transit Official API (Recommended)").tag(DataSourceType.acTransit)
                    Text("511.org SF Bay API").tag(DataSourceType.fiveEleven)
                }

                Text(
                    controller.settings.dataSource == .acTransit
                        ? "Recommended: batches multiple stops in one call with low-latency real-time polling."
                        : "Regional Bay Area feed. Default 511.org quota is 60 requests/hour across all polled stops."
                )
                .font(.caption)
                .foregroundStyle(.secondary)

                HStack(spacing: 16) {
                    if let acURL = URL(string: "https://api.actransit.org/") {
                        Link("Get AC Transit Token", destination: acURL)
                            .font(.caption)
                    }
                    if let f511URL = URL(string: "https://511.org/open-data/token") {
                        Link("Get 511.org Token", destination: f511URL)
                            .font(.caption)
                    }
                }
            }

            Section("Credentials") {
                HStack {
                    if revealToken {
                        TextField("API Token", text: activeTokenBinding)
                            .textFieldStyle(.roundedBorder)
                    } else {
                        SecureField("API Token", text: activeTokenBinding)
                            .textFieldStyle(.roundedBorder)
                    }

                    Button {
                        revealToken.toggle()
                    } label: {
                        Image(systemName: revealToken ? "eye.slash" : "eye")
                    }
                    .buttonStyle(.borderless)
                    .help(revealToken ? "Hide token" : "Reveal token")
                }

                if controller.settings.dataSource == .fiveEleven {
                    TextField("511 Operator ID", text: $controller.settings.fiveElevenOperatorId)
                        .textFieldStyle(.roundedBorder)
                }

                HStack(spacing: 10) {
                    Button {
                        runConnectionTest()
                    } label: {
                        if isTesting {
                            ProgressView().controlSize(.small)
                        } else {
                            Text("Test Connection")
                        }
                    }
                    .disabled(isTesting || controller.settings.activeToken.isEmpty)

                    if let testStatusMessage {
                        Label(
                            testStatusMessage,
                            systemImage: testSucceeded ? "checkmark.circle.fill" : "exclamationmark.triangle.fill"
                        )
                        .font(.caption)
                        .foregroundStyle(testSucceeded ? .green : .orange)
                        .lineLimit(2)
                    }
                }
            }

            Section("Polling & Preview") {
                Picker("Poll Interval", selection: $controller.settings.pollIntervalSeconds) {
                    Text("15 seconds").tag(15)
                    Text("30 seconds").tag(30)
                    Text("45 seconds").tag(45)
                    Text("60 seconds").tag(60)
                    Text("120 seconds").tag(120)
                    Text("180 seconds").tag(180)
                }

                if controller.settings.dataSource == .fiveEleven && controller.settings.pollIntervalSeconds < 60 {
                    Text("Polling 511.org faster than 60s can hit the default 60 requests/hour rate limit.")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }

                Toggle("Preview with Demo Data", isOn: $controller.settings.useDemoData)
            }
        }
        .formStyle(.grouped)
        .onChange(of: controller.settings.dataSource) { _, _ in
            testStatusMessage = nil
        }
    }

    private var activeTokenBinding: Binding<String> {
        Binding(
            get: {
                switch controller.settings.dataSource {
                case .acTransit:
                    return controller.settings.acTransitToken
                case .fiveEleven:
                    return controller.settings.fiveElevenToken
                }
            },
            set: { newValue in
                switch controller.settings.dataSource {
                case .acTransit:
                    controller.settings.acTransitToken = newValue
                case .fiveEleven:
                    controller.settings.fiveElevenToken = newValue
                }
            }
        )
    }

    private func runConnectionTest() {
        isTesting = true
        testStatusMessage = nil
        let source = controller.settings.dataSource
        let token = controller.settings.activeToken
        let operatorId = controller.settings.fiveElevenOperatorId

        Task {
            defer { isTesting = false }
            do {
                try await controller.testConnection(
                    dataSource: source,
                    token: token,
                    fiveElevenOperatorId: operatorId
                )
                testSucceeded = true
                testStatusMessage = "Connected to \(source.shortName)"
            } catch {
                testSucceeded = false
                testStatusMessage = error.localizedDescription
            }
        }
    }
}

private struct GeneralTabView: View {
    @ObservedObject var controller: AppController
    @State private var launchError: String?
    @State private var confirmReset = false

    var body: some View {
        Form {
            Section("Startup") {
                Toggle("Launch at Login", isOn: Binding(
                    get: { controller.launchManager.isEnabled },
                    set: { enabled in
                        do {
                            try controller.launchManager.setEnabled(enabled)
                            launchError = nil
                        } catch {
                            launchError = error.localizedDescription
                        }
                    }
                ))

                if !controller.launchManager.statusHint.isEmpty {
                    Text(controller.launchManager.statusHint)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if let launchError {
                    Text(launchError)
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }

            Section("Actions") {
                HStack(spacing: 12) {
                    Button("Refresh Now") {
                        controller.refreshNow()
                    }
                    Button("Reset Settings to Defaults", role: .destructive) {
                        confirmReset = true
                    }
                    Spacer()
                    Button("Quit 51B Tracker") {
                        controller.quit()
                    }
                }
            }
        }
        .formStyle(.grouped)
        .onAppear {
            controller.launchManager.refresh()
        }
        .alert("Reset all settings?", isPresented: $confirmReset) {
            Button("Cancel", role: .cancel) {}
            Button("Reset", role: .destructive) {
                controller.resetSettings()
            }
        } message: {
            Text("This clears your configured stops, tokens, and display preferences.")
        }
    }
}

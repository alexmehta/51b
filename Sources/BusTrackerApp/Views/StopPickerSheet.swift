import BusTrackerCore
import SwiftUI

struct StopPickerSheet: View {
    @ObservedObject var controller: AppController
    let initialRoutes: [String]
    var preferredSymbol: String = "↑"
    let onSelect: (TransitStopInfo, String?, String?) -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var routeQuery: String = "51B"
    @State private var availableRoutes: [TransitRoute] = []
    @State private var directions: [RouteDirection] = []
    @State private var selectedDirection: String = ""
    @State private var stops: [TransitStopInfo] = []
    @State private var searchText: String = ""
    @State private var isLoading = false
    @State private var errorMessage: String?

    var body: some View {
        let source = controller.settings.dataSource

        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Browse \(source.shortName) Stops")
                        .font(.headline)
                    Text("Select a stop to populate its 5-digit Stop ID.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Close") { dismiss() }
            }

            if controller.settings.activeToken.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "key.fill")
                        .font(.title2)
                        .foregroundStyle(.orange)
                    Text("API Token Required")
                        .font(.headline)
                    Text("Enter your \(source.shortName) API token in the API & Polling tab first to browse live stops.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                if source == .acTransit {
                    acTransitControls
                }

                HStack {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                    TextField("Search stop name or 5-digit Stop ID…", text: $searchText)
                        .textFieldStyle(.plain)
                    if !searchText.isEmpty {
                        Button {
                            searchText = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(7)
                .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))

                if let errorMessage {
                    Text(errorMessage)
                        .font(.caption)
                        .foregroundStyle(.orange)
                }

                if isLoading {
                    HStack {
                        Spacer()
                        ProgressView("Loading stops…")
                        Spacer()
                    }
                    .frame(maxHeight: .infinity)
                } else {
                    stopList
                }
            }
        }
        .padding(16)
        .frame(width: 580, height: 480)
        .task {
            routeQuery = initialRoutes.first ?? "51B"
            guard !controller.settings.activeToken.isEmpty else { return }
            await loadInitialData()
        }
    }

    private var acTransitControls: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text("Route:")
                    .font(.callout.weight(.medium))
                TextField("e.g. 51B", text: $routeQuery)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 90)
                    .onSubmit {
                        Task { await loadACTransitDirectionsAndStops() }
                    }

                if !availableRoutes.isEmpty {
                    Menu("Pick Route") {
                        ForEach(availableRoutes) { route in
                            Button("\(route.routeId) — \(route.description)") {
                                routeQuery = route.routeId
                                Task { await loadACTransitDirectionsAndStops() }
                            }
                        }
                    }
                    .frame(maxWidth: 160)
                }

                Button("Load") {
                    Task { await loadACTransitDirectionsAndStops() }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)

                Spacer()
            }

            if !directions.isEmpty {
                if directions.count <= 3 {
                    Picker("Direction", selection: $selectedDirection) {
                        ForEach(directions) { dir in
                            Text(directionLabel(for: dir)).tag(dir.id)
                        }
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: selectedDirection) { _, _ in
                        Task { await loadACTransitStopsOnly() }
                    }
                } else {
                    Picker("Direction", selection: $selectedDirection) {
                        ForEach(directions) { dir in
                            Text(directionLabel(for: dir)).tag(dir.id)
                        }
                    }
                    .onChange(of: selectedDirection) { _, _ in
                        Task { await loadACTransitStopsOnly() }
                    }
                }
            }
        }
    }

    private func directionLabel(for dir: RouteDirection) -> String {
        if let sym = TrackedStop.inferredSymbol(forDirection: dir.name) {
            return "\(sym) \(dir.name)"
        }
        return dir.name
    }

    private var stopList: some View {
        let filtered = filteredStops
        let currentDirection = directions.first { $0.id == selectedDirection }

        return List(filtered) { stop in
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(stop.name)
                        .font(.body)
                    HStack(spacing: 6) {
                        Text("Stop ID: \(stop.stopId)")
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                        if let currentDirection {
                            Text(directionLabel(for: currentDirection))
                                .font(.caption2.weight(.medium))
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(Color.accentColor.opacity(0.14), in: Capsule())
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                Spacer()
                Button("Select") {
                    let chosenRoute = controller.settings.dataSource == .acTransit
                        ? routeQuery.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
                        : nil
                    let chosenDirection = currentDirection?.name
                    onSelect(stop, chosenRoute, chosenDirection)
                    dismiss()
                }
                .controlSize(.small)
            }
            .padding(.vertical, 2)
        }
        .listStyle(.inset)
        .overlay {
            if filtered.isEmpty && !isLoading {
                Text("No matching stops found.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var filteredStops: [TransitStopInfo] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let matches: [TransitStopInfo]
        if query.isEmpty {
            matches = stops
        } else {
            matches = stops.filter {
                $0.name.lowercased().contains(query) || $0.stopId.lowercased().contains(query)
            }
        }
        return Array(matches.prefix(150))
    }

    private func loadInitialData() async {
        switch controller.settings.dataSource {
        case .acTransit:
            if let routes = try? await controller.fetchPickerRoutes() {
                availableRoutes = routes
            }
            await loadACTransitDirectionsAndStops()
        case .fiveEleven:
            await loadFiveElevenStops()
        }
    }

    private func loadACTransitDirectionsAndStops() async {
        let cleanRoute = routeQuery.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !cleanRoute.isEmpty else { return }

        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            let loadedDirs = try await controller.fetchPickerDirections(route: cleanRoute)
            directions = loadedDirs
            let matching = loadedDirs.first {
                TrackedStop.inferredSymbol(forDirection: $0.name) == preferredSymbol
            }
            if let matching {
                selectedDirection = matching.id
            } else if preferredSymbol == "↓" && loadedDirs.count > 1 {
                selectedDirection = loadedDirs[1].id
            } else {
                selectedDirection = loadedDirs.first?.id ?? ""
            }
            stops = try await controller.fetchPickerStops(
                route: cleanRoute,
                direction: selectedDirection.isEmpty ? nil : selectedDirection
            )
        } catch {
            errorMessage = error.localizedDescription
            stops = []
        }
    }

    private func loadACTransitStopsOnly() async {
        let cleanRoute = routeQuery.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !cleanRoute.isEmpty else { return }

        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            stops = try await controller.fetchPickerStops(
                route: cleanRoute,
                direction: selectedDirection.isEmpty ? nil : selectedDirection
            )
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func loadFiveElevenStops() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            stops = try await controller.fetchPickerStops(route: nil, direction: nil)
        } catch {
            errorMessage = error.localizedDescription
            stops = []
        }
    }
}

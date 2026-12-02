import BusTrackerCore
import SwiftUI

struct MenuBarPopoverView: View {
    @ObservedObject var controller: AppController
    let closePopover: () -> Void

    var body: some View {
        let settings = controller.settings

        VStack(alignment: .leading, spacing: 10) {
            headerView(settings: settings)

            if let banner = bannerState(settings: settings) {
                bannerView(banner)
            }

            Divider()

            ViewThatFits(in: .vertical) {
                stopsListContent(settings: settings)
                ScrollView {
                    stopsListContent(settings: settings)
                }
                .frame(height: 340)
            }

            Divider()

            footerView(settings: settings)
        }
        .padding(12)
        .frame(width: 340)
    }

    private func stopsListContent(settings: AppSettings) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if controller.snapshots.isEmpty {
                Text("No enabled stops. Open Settings to add a stop.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 16)
            } else {
                ForEach(controller.snapshots) { snapshot in
                    stopCard(snapshot: snapshot, settings: settings)
                }
            }
        }
    }

    private func headerView(settings: AppSettings) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "bus.fill")
                .foregroundStyle(Color.accentColor)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text("51B Bus Tracker")
                        .font(.headline)
                    Text(settings.useDemoData ? "Demo" : settings.dataSource.shortName)
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.secondary.opacity(0.16), in: Capsule())
                }
                if let last = controller.lastRefreshDate {
                    Text("Updated \(last, style: .relative) ago")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                } else {
                    Text("Waiting for first update")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            Button {
                controller.refreshNow()
            } label: {
                if controller.isRefreshing {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    Image(systemName: "arrow.clockwise")
                }
            }
            .buttonStyle(.borderless)
            .help("Refresh Now")
        }
    }

    private func bannerState(settings: AppSettings) -> (String, Color)? {
        if settings.useDemoData {
            return nil
        }
        if settings.activeToken.isEmpty {
            return ("Add your \(settings.dataSource.shortName) API token to start live tracking.", .orange)
        }
        let configured = settings.stops.filter { $0.isEnabled && !$0.trimmedStopId.isEmpty }
        if configured.isEmpty {
            return ("Configure at least one stop ID to view live bus arrivals.", .accentColor)
        }
        if let err = controller.globalError {
            return (err, .orange)
        }
        return nil
    }

    private func bannerView(_ banner: (String, Color)) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "info.circle.fill")
                .foregroundStyle(banner.1)
            Text(banner.0)
                .font(.caption)
                .lineLimit(2)
            Spacer()
            Button("Settings") {
                closePopover()
                controller.openSettings()
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.mini)
        }
        .padding(8)
        .background(banner.1.opacity(0.12), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private func stopCard(snapshot: StopArrivalSnapshot, settings: AppSettings) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text(snapshot.stop.symbol)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
                Text(snapshot.stop.effectiveLabel)
                    .font(.subheadline.weight(.semibold))
                if !snapshot.stop.trimmedStopId.isEmpty {
                    Text("#\(snapshot.stop.trimmedStopId)")
                        .font(.caption2.monospaced())
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if snapshot.stop.routes.isEmpty {
                    Text("All routes")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                } else {
                    Text(snapshot.stop.routes.joined(separator: ", "))
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
            }

            if snapshot.stop.trimmedStopId.isEmpty && !settings.useDemoData {
                Text("No Stop ID configured")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                let upcoming = Array(snapshot.predictions.prefix(4))
                if upcoming.isEmpty {
                    Text("No upcoming buses predicted")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(upcoming) { pred in
                        HStack(spacing: 6) {
                            RouteBadge(route: pred.route, fontSize: 10)
                            Text(pred.destination.isEmpty ? pred.direction : pred.destination)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                            Spacer()
                            if pred.isDelayed {
                                Text("DLY")
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(.orange)
                            }
                            if let time = pred.predictedTime {
                                Text(CountdownFormatter.clockTimeString(for: time))
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.tertiary)
                            }
                            let level = UrgencyEvaluator.evaluate(minutes: pred.minutes, config: settings.urgency)
                            Text(pred.shortCountdownText)
                                .font(.system(.callout, design: .rounded).weight(.bold).monospacedDigit())
                                .foregroundStyle(UrgencyStyle.swiftUIColor(for: level))
                                .frame(minWidth: 36, alignment: .trailing)
                        }
                    }
                }
            }
        }
        .padding(9)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private func footerView(settings: AppSettings) -> some View {
        VStack(spacing: 8) {
            Picker("Mode", selection: $controller.settings.displayMode) {
                ForEach(DisplayMode.allCases) { mode in
                    Text(mode.displayName).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            HStack {
                Toggle("Corner Widget", isOn: Binding(
                    get: { controller.settings.showCornerWidget },
                    set: { newValue in
                        controller.settings.showCornerWidget = newValue
                        controller.settings.enforceVisibleSurface()
                    }
                ))
                .toggleStyle(.checkbox)
                .font(.caption)

                Spacer()

                Button("Settings…") {
                    closePopover()
                    controller.openSettings()
                }
                .controlSize(.small)

                Button("Quit") {
                    controller.quit()
                }
                .controlSize(.small)
            }
        }
    }
}

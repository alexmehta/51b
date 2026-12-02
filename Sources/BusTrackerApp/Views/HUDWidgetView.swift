import AppKit
import BusTrackerCore
import SwiftUI

struct HUDWidgetView: View {
    @ObservedObject var controller: AppController
    @Binding var isExpandedDrawer: Bool
    let onSizeChange: () -> Void
    var glassBlendingMode: NSVisualEffectView.BlendingMode = .behindWindow

    @State private var isHovering = false

    var body: some View {
        let settings = controller.settings
        let metrics = HUDScaleMetrics(size: settings.widgetSize)

        VStack(alignment: .leading, spacing: 6) {
            mainRow(settings: settings, metrics: metrics)

            if isExpandedDrawer && settings.displayMode != .expanded && !controller.snapshots.isEmpty {
                Divider()
                    .opacity(0.35)
                expandedDrawerContent(settings: settings, metrics: metrics)
            }
        }
        .padding(.horizontal, metrics.horizontalPadding)
        .padding(.vertical, metrics.verticalPadding)
        .background(VisualEffectGlass(blendingMode: glassBlendingMode))
        .clipShape(RoundedRectangle(cornerRadius: metrics.cornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: metrics.cornerRadius, style: .continuous)
                .strokeBorder(Color.white.opacity(0.18), lineWidth: 0.75)
        )
        .contentShape(RoundedRectangle(cornerRadius: metrics.cornerRadius, style: .continuous))
        .onHover { hovering in
            isHovering = hovering
        }
        .onTapGesture {
            if needsSetupOrErrorAction(settings: settings) {
                controller.openSettings()
            } else if settings.displayMode != .expanded {
                isExpandedDrawer.toggle()
            }
        }
        .contextMenu {
            hudContextMenu(settings: settings)
        }
        .onChange(of: isExpandedDrawer) { _, _ in onSizeChange() }
        .onChange(of: controller.snapshots) { _, _ in onSizeChange() }
        .onChange(of: controller.settings.displayMode) { _, _ in onSizeChange() }
        .onChange(of: controller.settings.widgetSize) { _, _ in onSizeChange() }
        .onChange(of: controller.settings.stops) { _, _ in onSizeChange() }
        .onChange(of: controller.settings.useDemoData) { _, _ in onSizeChange() }
        .onChange(of: controller.globalError) { _, _ in onSizeChange() }
    }

    @ViewBuilder
    private func mainRow(settings: AppSettings, metrics: HUDScaleMetrics) -> some View {
        let configuredStops = settings.stops.filter { $0.isEnabled && !$0.trimmedStopId.isEmpty }

        if !settings.useDemoData && settings.activeToken.isEmpty {
            actionPill(icon: "key.fill", text: "Setup API Token", color: .orange, metrics: metrics)
        } else if !settings.useDemoData && configuredStops.isEmpty {
            actionPill(icon: "mappin.and.ellipse", text: "Pick Bus Stops", color: .accentColor, metrics: metrics)
        } else if let error = controller.globalError,
                  controller.snapshots.allSatisfy({ $0.predictions.isEmpty }) {
            actionPill(
                icon: "exclamationmark.triangle.fill",
                text: "API Error",
                color: .orange,
                metrics: metrics,
                helpText: error
            )
        } else {
            switch settings.displayMode {
            case .minimal:
                minimalRow(settings: settings, metrics: metrics)
            case .standard:
                standardRow(settings: settings, metrics: metrics)
            case .expanded:
                expandedAlwaysVisible(settings: settings, metrics: metrics)
            }
        }
    }

    private func actionPill(
        icon: String,
        text: String,
        color: Color,
        metrics: HUDScaleMetrics,
        helpText: String? = nil
    ) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: metrics.labelFontSize, weight: .semibold))
                .foregroundStyle(color)
            Text(text)
                .font(.system(size: metrics.labelFontSize, weight: .semibold))
            Image(systemName: "chevron.right")
                .font(.system(size: metrics.labelFontSize - 2, weight: .semibold))
                .foregroundStyle(.secondary)
        }
        .help(helpText ?? text)
    }

    private func minimalRow(settings: AppSettings, metrics: HUDScaleMetrics) -> some View {
        HStack(spacing: metrics.itemSpacing) {
            ForEach(Array(controller.snapshots.enumerated()), id: \.element.id) { idx, snapshot in
                if idx > 0 {
                    Divider().frame(height: metrics.dividerHeight).opacity(0.35)
                }
                HStack(spacing: 4) {
                    Text(snapshot.stop.symbol)
                        .font(.system(size: metrics.labelFontSize, weight: .semibold))
                        .foregroundStyle(.secondary)

                    if let first = snapshot.predictions.first {
                        if snapshot.stop.tracksMultipleRoutes {
                            RouteBadge(route: first.route, fontSize: metrics.badgeFontSize)
                        }
                        countdownText(for: first, settings: settings, fontSize: metrics.timeFontSize)
                    } else {
                        Text("--")
                            .font(.system(size: metrics.timeFontSize, weight: .semibold, design: .rounded))
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .fixedSize(horizontal: true, vertical: true)
    }

    private func standardRow(settings: AppSettings, metrics: HUDScaleMetrics) -> some View {
        HStack(spacing: metrics.itemSpacing) {
            ForEach(Array(controller.snapshots.enumerated()), id: \.element.id) { idx, snapshot in
                if idx > 0 {
                    Divider().frame(height: metrics.dividerHeight).opacity(0.35)
                }
                HStack(spacing: 5) {
                    Text(snapshot.stop.effectiveLabel)
                        .font(.system(size: metrics.labelFontSize, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)

                    if let first = snapshot.predictions.first {
                        if snapshot.stop.tracksMultipleRoutes {
                            RouteBadge(route: first.route, fontSize: metrics.badgeFontSize)
                        }
                        countdownText(for: first, settings: settings, fontSize: metrics.timeFontSize)
                    } else {
                        Text("--")
                            .font(.system(size: metrics.timeFontSize, weight: .semibold, design: .rounded))
                            .foregroundStyle(.secondary)
                    }
                }
            }

            if isHovering {
                hoverQuickButtons(metrics: metrics)
            }
        }
    }

    private func expandedAlwaysVisible(settings: AppSettings, metrics: HUDScaleMetrics) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "bus.fill")
                    .font(.system(size: metrics.badgeFontSize, weight: .semibold))
                    .foregroundStyle(.secondary)
                Text(settings.useDemoData ? "Demo Arrivals" : "Live Arrivals")
                    .font(.system(size: metrics.badgeFontSize, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer(minLength: 8)
                if isHovering || controller.isRefreshing {
                    hoverQuickButtons(metrics: metrics)
                }
            }

            HStack(alignment: .top, spacing: metrics.itemSpacing + 4) {
                ForEach(Array(controller.snapshots.enumerated()), id: \.element.id) { idx, snapshot in
                    if idx > 0 {
                        Divider().frame(height: 36).opacity(0.35)
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 4) {
                            Text(snapshot.stop.symbol)
                                .font(.system(size: metrics.labelFontSize - 1, weight: .bold))
                                .foregroundStyle(.secondary)
                            Text(snapshot.stop.effectiveLabel)
                                .font(.system(size: metrics.labelFontSize, weight: .semibold))
                                .lineLimit(1)
                        }

                        let upcoming = Array(snapshot.predictions.prefix(3))
                        if upcoming.isEmpty {
                            Text("No buses")
                                .font(.system(size: metrics.labelFontSize - 1))
                                .foregroundStyle(.secondary)
                        } else {
                            HStack(spacing: 6) {
                                ForEach(upcoming) { pred in
                                    HStack(spacing: 3) {
                                        RouteBadge(route: pred.route, fontSize: metrics.badgeFontSize)
                                        countdownText(for: pred, settings: settings, fontSize: metrics.timeFontSize - 1)
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
        .fixedSize(horizontal: true, vertical: true)
    }

    private func expandedDrawerContent(settings: AppSettings, metrics: HUDScaleMetrics) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(controller.snapshots) { snapshot in
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 4) {
                        Text(snapshot.stop.symbol)
                            .font(.system(size: metrics.badgeFontSize, weight: .bold))
                            .foregroundStyle(.secondary)
                        Text(snapshot.stop.effectiveLabel)
                            .font(.system(size: metrics.badgeFontSize + 1, weight: .semibold))
                        if !snapshot.stop.trimmedStopId.isEmpty {
                            Text("#\(snapshot.stop.trimmedStopId)")
                                .font(.system(size: metrics.badgeFontSize - 1, design: .monospaced))
                                .foregroundStyle(.tertiary)
                        }
                    }

                    let upcoming = Array(snapshot.predictions.prefix(3))
                    if upcoming.isEmpty {
                        Text("No upcoming arrivals")
                            .font(.system(size: metrics.badgeFontSize))
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(upcoming) { pred in
                            HStack(spacing: 6) {
                                RouteBadge(route: pred.route, fontSize: metrics.badgeFontSize)
                                Text(pred.destination.isEmpty ? pred.direction : pred.destination)
                                    .font(.system(size: metrics.badgeFontSize))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                Spacer(minLength: 8)
                                if let predicted = pred.predictedTime {
                                    Text(CountdownFormatter.clockTimeString(for: predicted))
                                        .font(.system(size: metrics.badgeFontSize - 1, design: .monospaced))
                                        .foregroundStyle(.tertiary)
                                }
                                countdownText(for: pred, settings: settings, fontSize: metrics.labelFontSize)
                            }
                        }
                    }
                }
            }

            HStack {
                if let error = controller.globalError {
                    Text(error)
                        .font(.system(size: 10))
                        .foregroundStyle(.orange)
                        .lineLimit(1)
                }
                Spacer()
                Button {
                    controller.refreshNow()
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                        .font(.system(size: 10, weight: .medium))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)

                Button {
                    controller.openSettings()
                } label: {
                    Label("Settings", systemImage: "gearshape")
                        .font(.system(size: 10, weight: .medium))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
            }
            .padding(.top, 2)
        }
        .frame(minWidth: 230)
    }

    private func hoverQuickButtons(metrics: HUDScaleMetrics) -> some View {
        HStack(spacing: 4) {
            Button {
                controller.refreshNow()
            } label: {
                Image(systemName: controller.isRefreshing ? "arrow.triangle.2.circlepath" : "arrow.clockwise")
                    .font(.system(size: metrics.badgeFontSize, weight: .medium))
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help("Refresh Now")

            Button {
                controller.openSettings()
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: metrics.badgeFontSize, weight: .medium))
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help("Settings")
        }
        .padding(.leading, 2)
    }

    private func countdownText(for prediction: BusPrediction, settings: AppSettings, fontSize: CGFloat) -> some View {
        let level = UrgencyEvaluator.evaluate(minutes: prediction.minutes, config: settings.urgency)
        return Text(prediction.shortCountdownText)
            .font(.system(size: fontSize, weight: .bold, design: .rounded).monospacedDigit())
            .foregroundStyle(UrgencyStyle.swiftUIColor(for: level))
    }

    private func needsSetupOrErrorAction(settings: AppSettings) -> Bool {
        if settings.useDemoData { return false }
        if settings.activeToken.isEmpty { return true }
        let configured = settings.stops.filter { $0.isEnabled && !$0.trimmedStopId.isEmpty }
        if configured.isEmpty { return true }
        return controller.globalError != nil && controller.snapshots.allSatisfy { $0.predictions.isEmpty }
    }

    @ViewBuilder
    private func hudContextMenu(settings: AppSettings) -> some View {
        Button("Refresh Now") { controller.refreshNow() }
        Divider()
        Menu("Display Mode") {
            ForEach(DisplayMode.allCases) { mode in
                Button {
                    controller.setDisplayMode(mode)
                } label: {
                    if settings.displayMode == mode {
                        Label(mode.displayName, systemImage: "checkmark")
                    } else {
                        Text(mode.displayName)
                    }
                }
            }
        }
        Menu("Corner Position") {
            ForEach(ScreenCorner.allCases) { corner in
                Button {
                    controller.setCorner(corner)
                } label: {
                    if settings.corner == corner {
                        Label(corner.displayName, systemImage: "checkmark")
                    } else {
                        Text(corner.displayName)
                    }
                }
            }
        }
        Menu("Window Layer") {
            ForEach(WindowLayerMode.allCases) { layer in
                Button {
                    controller.setWindowLayer(layer)
                } label: {
                    if settings.windowLayer == layer {
                        Label(layer.displayName, systemImage: "checkmark")
                    } else {
                        Text(layer.displayName)
                    }
                }
            }
        }
        Divider()
        Button("Settings…") { controller.openSettings() }
        Button("Quit 51B Tracker") { controller.quit() }
    }
}

private struct HUDScaleMetrics {
    let labelFontSize: CGFloat
    let timeFontSize: CGFloat
    let badgeFontSize: CGFloat
    let horizontalPadding: CGFloat
    let verticalPadding: CGFloat
    let itemSpacing: CGFloat
    let dividerHeight: CGFloat
    let cornerRadius: CGFloat

    init(size: WidgetSize) {
        switch size {
        case .compact:
            labelFontSize = 11
            timeFontSize = 13
            badgeFontSize = 9
            horizontalPadding = 10
            verticalPadding = 6
            itemSpacing = 8
            dividerHeight = 14
            cornerRadius = 11
        case .regular:
            labelFontSize = 12
            timeFontSize = 14.5
            badgeFontSize = 10
            horizontalPadding = 12
            verticalPadding = 8
            itemSpacing = 10
            dividerHeight = 16
            cornerRadius = 13
        case .large:
            labelFontSize = 14
            timeFontSize = 17
            badgeFontSize = 11
            horizontalPadding = 15
            verticalPadding = 10
            itemSpacing = 12
            dividerHeight = 20
            cornerRadius = 15
        }
    }
}

private struct VisualEffectGlass: NSViewRepresentable {
    var blendingMode: NSVisualEffectView.BlendingMode = .behindWindow

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = blendingMode
        view.state = .active
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.blendingMode = blendingMode
    }
}

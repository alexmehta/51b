import AppKit
import BusTrackerCore
import SwiftUI

@MainActor
enum ScreenshotExporter {
    static func exportAll(to outputDirectory: String) {
        let dirURL = URL(fileURLWithPath: outputDirectory, isDirectory: true)
        try? FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)

        let suiteName = "BusTracker51B.ScreenshotPreview.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let now = Date()
        let stops = [
            TrackedStop(stopId: "51188", label: "Marina", symbol: "↑", routes: ["51B", "27", "22"], isEnabled: true),
            TrackedStop(stopId: "55991", label: "Rockridge", symbol: "↓", routes: ["51B", "27"], isEnabled: true)
        ]

        let snapshots = [
            StopArrivalSnapshot(
                stop: stops[0],
                predictions: [
                    BusPrediction(
                        id: "p1", stopId: "51188", stopName: "College Av & Rockridge BART",
                        route: "51B", direction: "Northbound", destination: "Berkeley Marina",
                        minutes: 3, isDue: false, isDelayed: false,
                        predictedTime: now.addingTimeInterval(3 * 60)
                    ),
                    BusPrediction(
                        id: "p2", stopId: "51188", stopName: "College Av & Rockridge BART",
                        route: "27", direction: "Northbound", destination: "Emeryville",
                        minutes: 8, isDue: false, isDelayed: false,
                        predictedTime: now.addingTimeInterval(8 * 60)
                    ),
                    BusPrediction(
                        id: "p3", stopId: "51188", stopName: "College Av & Rockridge BART",
                        route: "22", direction: "Northbound", destination: "Downtown Oakland",
                        minutes: 15, isDue: false, isDelayed: false,
                        predictedTime: now.addingTimeInterval(15 * 60)
                    )
                ],
                lastUpdated: now
            ),
            StopArrivalSnapshot(
                stop: stops[1],
                predictions: [
                    BusPrediction(
                        id: "p4", stopId: "55991", stopName: "College Av & Ashby Av",
                        route: "51B", direction: "Southbound", destination: "Rockridge BART",
                        minutes: 5, isDue: false, isDelayed: false,
                        predictedTime: now.addingTimeInterval(5 * 60)
                    ),
                    BusPrediction(
                        id: "p5", stopId: "55991", stopName: "College Av & Ashby Av",
                        route: "27", direction: "Southbound", destination: "UC Berkeley",
                        minutes: 11, isDue: false, isDelayed: false,
                        predictedTime: now.addingTimeInterval(11 * 60)
                    ),
                    BusPrediction(
                        id: "p6", stopId: "55991", stopName: "College Av & Ashby Av",
                        route: "51B", direction: "Southbound", destination: "Rockridge BART",
                        minutes: 19, isDue: false, isDelayed: false,
                        predictedTime: now.addingTimeInterval(19 * 60)
                    )
                ],
                lastUpdated: now
            )
        ]

        func makeController(mode: DisplayMode) -> AppController {
            let persistence = SettingsPersistence(defaults: defaults, key: "preview-\(mode.rawValue)-\(UUID().uuidString)")
            let controller = AppController(persistence: persistence)
            var settings = AppSettings(
                dataSource: .acTransit,
                acTransitToken: "",
                fiveElevenToken: "",
                useDemoData: true,
                stops: stops,
                pollIntervalSeconds: 30,
                showCornerWidget: true,
                showMenuBarLiveTimes: true,
                displayMode: mode,
                corner: .topRight,
                windowLayer: .floating,
                widgetSize: .regular,
                widgetOpacity: 0.94,
                edgeInset: 16,
                urgency: UrgencyConfig(isEnabled: true, urgentMinutes: 5, soonMinutes: 10, tooCloseMinutes: 0)
            )
            settings.clampValues()
            controller.applyPreviewState(settings: settings, snapshots: snapshots, lastUpdated: now)
            return controller
        }

        let standardController = makeController(mode: .standard)
        let minimalController = makeController(mode: .minimal)
        let expandedController = makeController(mode: .expanded)
        let drawerController = makeController(mode: .standard)

        let cornerShowcase = CornerModesShowcaseView(
            standardController: standardController,
            minimalController: minimalController,
            expandedController: expandedController,
            drawerController: drawerController
        )
        renderView(
            cornerShowcase,
            size: CGSize(width: 960, height: 500),
            appearance: .darkAqua,
            to: dirURL.appendingPathComponent("corner-modes.png")
        )

        let popoverShowcase = MenuBarPopoverShowcaseView(controller: standardController)
        renderView(
            popoverShowcase,
            size: CGSize(width: 440, height: 480),
            appearance: .darkAqua,
            to: dirURL.appendingPathComponent("menubar-popover.png")
        )

        let stopsSettings = SettingsView(controller: standardController, initialTab: .stops)
            .background(Color(nsColor: .windowBackgroundColor))
        renderView(
            stopsSettings,
            size: CGSize(width: 700, height: 520),
            appearance: .aqua,
            to: dirURL.appendingPathComponent("settings-stops.png")
        )

        let displaySettings = SettingsView(controller: standardController, initialTab: .display)
            .background(Color(nsColor: .windowBackgroundColor))
        renderView(
            displaySettings,
            size: CGSize(width: 700, height: 830),
            appearance: .aqua,
            to: dirURL.appendingPathComponent("settings-display.png")
        )
    }

    private static func renderView<V: View>(
        _ view: V,
        size: CGSize,
        appearance: NSAppearance.Name,
        to url: URL
    ) {
        let appAppearance = NSAppearance(named: appearance)
        let hosting = NSHostingView(rootView: view.frame(width: size.width, height: size.height))
        hosting.frame = NSRect(origin: .zero, size: size)
        hosting.appearance = appAppearance

        let window = NSWindow(
            contentRect: NSRect(origin: NSPoint(x: -20000, y: -20000), size: size),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.appearance = appAppearance
        window.isOpaque = false
        window.backgroundColor = .clear
        window.contentView = hosting
        window.orderBack(nil)
        window.displayIfNeeded()

        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.25))
        hosting.layoutSubtreeIfNeeded()

        let scale = 2
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: Int(size.width) * scale,
            pixelsHigh: Int(size.height) * scale,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            window.close()
            return
        }
        rep.size = size
        hosting.cacheDisplay(in: hosting.bounds, to: rep)

        if let pngData = rep.representation(using: .png, properties: [:]) {
            try? pngData.write(to: url)
        }
        window.close()
    }
}

private struct DesktopBackdrop: View {
    var body: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.06, green: 0.09, blue: 0.16),
                    Color(red: 0.09, green: 0.15, blue: 0.25),
                    Color(red: 0.05, green: 0.08, blue: 0.14)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            RadialGradient(
                colors: [Color.cyan.opacity(0.18), Color.clear],
                center: .topTrailing,
                startRadius: 30,
                endRadius: 420
            )
            RadialGradient(
                colors: [Color.indigo.opacity(0.20), Color.clear],
                center: .bottomLeading,
                startRadius: 20,
                endRadius: 380
            )
        }
    }
}

private struct CornerModesShowcaseView: View {
    let standardController: AppController
    let minimalController: AppController
    let expandedController: AppController
    let drawerController: AppController

    var body: some View {
        ZStack(alignment: .top) {
            DesktopBackdrop()

            VStack(spacing: 22) {
                simulatedMenuBar

                VStack(alignment: .leading, spacing: 18) {
                    HStack(alignment: .top, spacing: 24) {
                        modeCard(title: "Mode 1 · Standard", subtitle: "Short labels + next bus") {
                            HUDWidgetView(
                                controller: standardController,
                                isExpandedDrawer: .constant(false),
                                onSizeChange: {},
                                glassBlendingMode: .withinWindow
                            )
                            .fixedSize()
                        }
                        modeCard(title: "Mode 2 · Minimal", subtitle: "Arrows + countdown only") {
                            HUDWidgetView(
                                controller: minimalController,
                                isExpandedDrawer: .constant(false),
                                onSizeChange: {},
                                glassBlendingMode: .withinWindow
                            )
                            .fixedSize()
                        }
                    }

                    HStack(alignment: .top, spacing: 24) {
                        modeCard(title: "Mode 3 · Expanded", subtitle: "Next 3 arrivals always visible") {
                            HUDWidgetView(
                                controller: expandedController,
                                isExpandedDrawer: .constant(false),
                                onSizeChange: {},
                                glassBlendingMode: .withinWindow
                            )
                            .fixedSize()
                        }
                        modeCard(title: "Interactive Drawer", subtitle: "Click widget to inspect upcoming arrivals") {
                            HUDWidgetView(
                                controller: drawerController,
                                isExpandedDrawer: .constant(true),
                                onSizeChange: {},
                                glassBlendingMode: .withinWindow
                            )
                            .fixedSize()
                        }
                    }
                }
                .padding(.horizontal, 28)

                Spacer(minLength: 0)
            }
        }
    }

    private var simulatedMenuBar: some View {
        HStack(spacing: 12) {
            Image(systemName: "apple.logo")
                .font(.system(size: 13))
            Text("Finder")
                .font(.system(size: 12, weight: .semibold))
            Text("File   Edit   View   Window   Help")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            Spacer()
            HStack(spacing: 5) {
                Image(systemName: "bus.fill")
                    .font(.system(size: 11, weight: .semibold))
                Text("Marina")
                Text("51B").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(.secondary)
                Text("3m").fontWeight(.semibold).foregroundStyle(Color(nsColor: .systemRed))
                Text("·").foregroundStyle(.tertiary)
                Text("Rockridge")
                Text("51B").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(.secondary)
                Text("5m").fontWeight(.semibold).foregroundStyle(Color(nsColor: .systemRed))
            }
            .font(.system(size: 12, weight: .medium).monospacedDigit())
            Image(systemName: "wifi")
                .font(.system(size: 11))
            Text("Tue 11:08 PM")
                .font(.system(size: 12, weight: .medium))
        }
        .padding(.horizontal, 14)
        .frame(height: 28)
        .background(Color.black.opacity(0.45))
    }

    private func modeCard<Content: View>(
        title: String,
        subtitle: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.68))
            }
            content()
                .shadow(color: .black.opacity(0.35), radius: 12, y: 6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct MenuBarPopoverShowcaseView: View {
    let controller: AppController

    var body: some View {
        ZStack(alignment: .topTrailing) {
            DesktopBackdrop()

            VStack(alignment: .trailing, spacing: 6) {
                HStack(spacing: 12) {
                    Spacer()
                    HStack(spacing: 5) {
                        Image(systemName: "bus.fill")
                            .font(.system(size: 11, weight: .semibold))
                        Text("Marina")
                        Text("51B").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(.secondary)
                        Text("3m").fontWeight(.semibold).foregroundStyle(Color(nsColor: .systemRed))
                        Text("·").foregroundStyle(.tertiary)
                        Text("Rockridge")
                        Text("51B").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(.secondary)
                        Text("5m").fontWeight(.semibold).foregroundStyle(Color(nsColor: .systemRed))
                    }
                    .font(.system(size: 12, weight: .medium).monospacedDigit())
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.white.opacity(0.18), in: RoundedRectangle(cornerRadius: 5))

                    Image(systemName: "wifi")
                        .font(.system(size: 11))
                    Text("Tue 11:08 PM")
                        .font(.system(size: 12, weight: .medium))
                }
                .padding(.horizontal, 14)
                .frame(height: 28)
                .background(Color.black.opacity(0.45))

                MenuBarPopoverView(controller: controller, closePopover: {})
                    .fixedSize()
                    .background(Color(nsColor: .windowBackgroundColor).opacity(0.95))
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.16), lineWidth: 1)
                    )
                    .shadow(color: .black.opacity(0.42), radius: 18, y: 8)
                    .padding(.trailing, 26)
            }
        }
    }
}

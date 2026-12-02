import AppKit
import BusTrackerCore
import SwiftUI

@MainActor
final class StatusBarController: NSObject {
    private let statusItem: NSStatusItem
    private let popover: NSPopover
    private weak var controller: AppController?
    private var currentSettings: AppSettings

    init(controller: AppController) {
        self.controller = controller
        self.currentSettings = controller.settings
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        self.popover = NSPopover()
        super.init()

        popover.behavior = .transient
        popover.animates = true
        popover.contentViewController = NSHostingController(
            rootView: MenuBarPopoverView(controller: controller, closePopover: { [weak self] in
                self?.popover.performClose(nil)
            })
        )

        if let button = statusItem.button {
            button.imagePosition = .imageLeading
            button.target = self
            button.action = #selector(handleStatusBarClick(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            if let image = NSImage(systemSymbolName: "bus.fill", accessibilityDescription: "51B Bus Tracker") {
                image.isTemplate = true
                button.image = image.withSymbolConfiguration(.init(pointSize: 12, weight: .semibold))
            }
        }
    }

    func update(settings: AppSettings, snapshots: [StopArrivalSnapshot]) {
        currentSettings = settings
        let shouldShow = settings.showMenuBarLiveTimes
            || settings.showMenuBarIconWhenTimesHidden
            || !settings.showCornerWidget
        statusItem.isVisible = shouldShow

        guard let button = statusItem.button else { return }
        if settings.showMenuBarLiveTimes {
            button.attributedTitle = buildAttributedTitle(settings: settings, snapshots: snapshots)
        } else {
            button.attributedTitle = NSAttributedString()
            button.title = ""
        }
    }

    private func buildAttributedTitle(
        settings: AppSettings,
        snapshots: [StopArrivalSnapshot]
    ) -> NSAttributedString {
        let active = snapshots.filter {
            $0.stop.isEnabled && (!$0.stop.trimmedStopId.isEmpty || !$0.predictions.isEmpty)
        }
        let baseAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium),
            .foregroundColor: NSColor.labelColor
        ]

        if active.isEmpty {
            if settings.useDemoData {
                return NSAttributedString(string: " Demo", attributes: baseAttrs)
            }
            return NSAttributedString(string: " Setup", attributes: baseAttrs)
        }

        let result = NSMutableAttributedString(string: " ", attributes: baseAttrs)
        for (idx, snapshot) in active.enumerated() {
            if idx > 0 {
                result.append(NSAttributedString(string: " · ", attributes: [
                    .font: NSFont.systemFont(ofSize: 11, weight: .regular),
                    .foregroundColor: NSColor.tertiaryLabelColor
                ]))
            }

            let prefix = settings.displayMode == .minimal
                ? snapshot.stop.symbol
                : snapshot.stop.effectiveLabel
            result.append(NSAttributedString(string: "\(prefix) ", attributes: baseAttrs))

            let limit = settings.displayMode == .expanded ? 2 : 1
            let upcoming = Array(snapshot.predictions.prefix(limit))
            if upcoming.isEmpty {
                result.append(NSAttributedString(string: "--", attributes: [
                    .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .regular),
                    .foregroundColor: NSColor.secondaryLabelColor
                ]))
                continue
            }

            let includeRoute = snapshot.stop.tracksMultipleRoutes || settings.displayMode == .expanded
            for (pIdx, pred) in upcoming.enumerated() {
                if pIdx > 0 {
                    result.append(NSAttributedString(string: ",", attributes: baseAttrs))
                }
                if includeRoute {
                    result.append(NSAttributedString(string: "\(pred.route) ", attributes: [
                        .font: NSFont.systemFont(ofSize: 10.5, weight: .semibold),
                        .foregroundColor: NSColor.secondaryLabelColor
                    ]))
                }
                let level = UrgencyEvaluator.evaluate(minutes: pred.minutes, config: settings.urgency)
                let color = settings.urgency.isEnabled ? UrgencyStyle.nsColor(for: level) : NSColor.labelColor
                result.append(NSAttributedString(string: pred.shortCountdownText, attributes: [
                    .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .semibold),
                    .foregroundColor: color
                ]))
            }
        }
        return result
    }

    @objc private func handleStatusBarClick(_ sender: NSStatusBarButton) {
        if NSApp.currentEvent?.type == .rightMouseUp {
            popover.performClose(nil)
            let menu = buildContextMenu()
            menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.height + 4), in: sender)
            return
        }

        if popover.isShown {
            popover.performClose(sender)
        } else {
            popover.show(relativeTo: sender.bounds, of: sender, preferredEdge: .minY)
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    private func buildContextMenu() -> NSMenu {
        let menu = NSMenu()

        let refreshItem = NSMenuItem(title: "Refresh Now", action: #selector(refreshAction), keyEquivalent: "r")
        refreshItem.target = self
        menu.addItem(refreshItem)

        let cornerToggle = NSMenuItem(
            title: "Show Corner Widget",
            action: #selector(toggleCornerAction),
            keyEquivalent: ""
        )
        cornerToggle.target = self
        cornerToggle.state = currentSettings.showCornerWidget ? .on : .off
        menu.addItem(cornerToggle)

        let modeMenu = NSMenu()
        for mode in DisplayMode.allCases {
            let item = NSMenuItem(
                title: mode.displayName,
                action: #selector(selectDisplayModeAction(_:)),
                keyEquivalent: ""
            )
            item.target = self
            item.representedObject = mode.rawValue
            item.state = currentSettings.displayMode == mode ? .on : .off
            modeMenu.addItem(item)
        }
        let modeParent = NSMenuItem(title: "Display Mode", action: nil, keyEquivalent: "")
        modeParent.submenu = modeMenu
        menu.addItem(modeParent)

        let cornerMenu = NSMenu()
        for corner in ScreenCorner.allCases {
            let item = NSMenuItem(
                title: corner.displayName,
                action: #selector(selectCornerAction(_:)),
                keyEquivalent: ""
            )
            item.target = self
            item.representedObject = corner.rawValue
            item.state = currentSettings.corner == corner ? .on : .off
            cornerMenu.addItem(item)
        }
        let cornerParent = NSMenuItem(title: "Corner Position", action: nil, keyEquivalent: "")
        cornerParent.submenu = cornerMenu
        menu.addItem(cornerParent)

        menu.addItem(.separator())

        let settingsItem = NSMenuItem(title: "Settings…", action: #selector(openSettingsAction), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)

        let quitItem = NSMenuItem(title: "Quit 51B Tracker", action: #selector(quitAction), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        return menu
    }

    @objc private func refreshAction() {
        controller?.refreshNow()
    }

    @objc private func toggleCornerAction() {
        controller?.toggleCornerWidget()
    }

    @objc private func selectDisplayModeAction(_ sender: NSMenuItem) {
        if let raw = sender.representedObject as? String, let mode = DisplayMode(rawValue: raw) {
            controller?.setDisplayMode(mode)
        }
    }

    @objc private func selectCornerAction(_ sender: NSMenuItem) {
        if let raw = sender.representedObject as? String, let corner = ScreenCorner(rawValue: raw) {
            controller?.setCorner(corner)
        }
    }

    @objc private func openSettingsAction() {
        controller?.openSettings()
    }

    @objc private func quitAction() {
        controller?.quit()
    }
}

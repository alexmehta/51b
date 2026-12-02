import AppKit
import BusTrackerCore
import SwiftUI

@MainActor
final class HUDPanelController {
    private let panel: NSPanel
    private let hostingView: NSHostingView<HUDRootContainer>
    private weak var controller: AppController?
    private var currentSettings: AppSettings
    nonisolated(unsafe) private var screenObserver: NSObjectProtocol?

    init(controller: AppController) {
        self.controller = controller
        self.currentSettings = controller.settings

        let container = HUDRootContainer(controller: controller, onSizeChange: {})
        let hosting = NSHostingView(rootView: container)
        hosting.translatesAutoresizingMaskIntoConstraints = true
        self.hostingView = hosting

        let hudPanel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 220, height: 48),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        hudPanel.isFloatingPanel = true
        hudPanel.becomesKeyOnlyIfNeeded = true
        hudPanel.isOpaque = false
        hudPanel.backgroundColor = .clear
        hudPanel.hasShadow = true
        hudPanel.hidesOnDeactivate = false
        hudPanel.isMovableByWindowBackground = false
        hudPanel.contentView = hosting
        self.panel = hudPanel

        hosting.rootView = HUDRootContainer(controller: controller) { [weak self] in
            self?.reposition()
        }

        self.screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.reposition()
            }
        }
    }

    deinit {
        if let screenObserver {
            NotificationCenter.default.removeObserver(screenObserver)
        }
    }

    func apply(settings: AppSettings) {
        currentSettings = settings
        panel.alphaValue = settings.widgetOpacity

        switch settings.windowLayer {
        case .floating:
            panel.level = .floating
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        case .desktop:
            let desktopLevel = Int(CGWindowLevelForKey(.desktopIconWindow)) + 1
            panel.level = NSWindow.Level(rawValue: desktopLevel)
            panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        }

        if settings.showCornerWidget {
            reposition()
            panel.orderFrontRegardless()
        } else {
            panel.orderOut(nil)
        }
    }

    func reposition() {
        guard currentSettings.showCornerWidget else { return }

        DispatchQueue.main.async { [weak self] in
            guard let self, self.currentSettings.showCornerWidget else { return }
            self.hostingView.invalidateIntrinsicContentSize()
            self.hostingView.layoutSubtreeIfNeeded()
            let fitting = self.hostingView.fittingSize
            let size = NSSize(
                width: max(80, ceil(fitting.width)),
                height: max(30, ceil(fitting.height))
            )

            guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
            let frame = screen.visibleFrame
            let inset = CGFloat(self.currentSettings.edgeInset)

            let origin: NSPoint = switch self.currentSettings.corner {
            case .topLeft:
                NSPoint(x: frame.minX + inset, y: frame.maxY - size.height - inset)
            case .topRight:
                NSPoint(x: frame.maxX - size.width - inset, y: frame.maxY - size.height - inset)
            case .bottomLeft:
                NSPoint(x: frame.minX + inset, y: frame.minY + inset)
            case .bottomRight:
                NSPoint(x: frame.maxX - size.width - inset, y: frame.minY + inset)
            }

            self.panel.setFrame(NSRect(origin: origin, size: size), display: true)
        }
    }
}

private struct HUDRootContainer: View {
    @ObservedObject var controller: AppController
    let onSizeChange: () -> Void
    @State private var isExpandedDrawer = false

    var body: some View {
        HUDWidgetView(
            controller: controller,
            isExpandedDrawer: $isExpandedDrawer,
            onSizeChange: onSizeChange
        )
    }
}

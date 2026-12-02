import AppKit
import SwiftUI

@MainActor
final class SettingsWindowController {
    private var window: NSWindow?
    private weak var controller: AppController?

    init(controller: AppController) {
        self.controller = controller
    }

    func show() {
        guard let controller else { return }
        if let window {
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
            return
        }

        let hosting = NSHostingController(rootView: SettingsView(controller: controller))
        let win = NSWindow(contentViewController: hosting)
        win.title = "51B Tracker Settings"
        win.setContentSize(NSSize(width: 680, height: 560))
        win.minSize = NSSize(width: 600, height: 480)
        win.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        win.center()
        win.isReleasedWhenClosed = false
        self.window = win

        NSApp.activate(ignoringOtherApps: true)
        win.makeKeyAndOrderFront(nil)
    }
}

import Foundation
import ServiceManagement

@MainActor
final class LaunchAtLoginManager: ObservableObject {
    @Published private(set) var isEnabled: Bool = false
    @Published private(set) var statusHint: String = ""

    init() {
        refresh()
    }

    func refresh() {
        let status = SMAppService.mainApp.status
        isEnabled = (status == .enabled)
        switch status {
        case .enabled:
            statusHint = "Enabled — launches automatically when you sign in."
        case .requiresApproval:
            statusHint = "Requires approval in System Settings → General → Login Items."
        case .notRegistered:
            statusHint = "Not registered. Move 51B Tracker.app to /Applications for reliable login launch."
        case .notFound:
            statusHint = "Unavailable when running outside a signed .app bundle."
        @unknown default:
            statusHint = ""
        }
    }

    func setEnabled(_ enabled: Bool) throws {
        if enabled {
            try SMAppService.mainApp.register()
        } else {
            try SMAppService.mainApp.unregister()
        }
        refresh()
    }
}

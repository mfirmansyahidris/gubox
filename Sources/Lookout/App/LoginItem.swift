import LookoutKit
import Observation
import ServiceManagement

/// Starts the menu bar helper at login through `SMAppService`. The helper is
/// registered from the dashboard, which contains it in `Contents/Library/LoginItems`.
@MainActor
@Observable
final class LoginItem {
    private(set) var isEnabled = false
    private(set) var needsApproval = false

    @ObservationIgnored private let service = SMAppService.loginItem(identifier: LookoutProcess.menuBarID)

    init() {
        refresh()
    }

    func setEnabled(_ enabled: Bool) {
        do {
            if enabled {
                try service.register()
            } else {
                try service.unregister()
            }
        } catch {
            // The status below reflects whatever macOS decided.
        }
        refresh()
    }

    func refresh() {
        isEnabled = service.status == .enabled || service.status == .requiresApproval
        needsApproval = service.status == .requiresApproval
    }
}

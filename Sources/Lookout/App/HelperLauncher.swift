import AppKit
import LookoutKit

/// Starts the helper apps bundled in `Contents/Library/LoginItems`.
@MainActor
enum HelperLauncher {
    static func startMenuBarHelper() {
        guard !LookoutProcess.isRunning(LookoutProcess.menuBarID),
              let url = LookoutProcess.helperURL(named: "LookoutBar") else { return }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        configuration.addsToRecentItems = false
        NSWorkspace.shared.openApplication(at: url, configuration: configuration)
    }
}

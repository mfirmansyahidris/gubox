import AppKit
import LookoutKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let environment = AppEnvironment()

    func applicationDidFinishLaunching(_ notification: Notification) {
        environment.start()
    }

    /// Closing the dashboard quits this process entirely; the menu bar helper keeps running.
    /// During an update it stays until the new version is open.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        !environment.updates.isRestarting
    }

    /// Opening Lookout again (Finder, Spotlight) brings the dashboard back.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        environment.dashboard.show()
        return true
    }
}

import AppKit
import GuBoxKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let environment: AppEnvironment

    override init() {
        LookoutImport.run()
        environment = AppEnvironment()
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        environment.start()
    }

    /// Closing the dashboard quits this process entirely; the menu bar helper keeps running.
    /// During an update it stays until the new version is open, and after uninstalling until
    /// the settings are gone.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        !environment.updates.isRestarting && !Uninstaller.isFinishing
    }

    /// A recording ends with the dashboard, and takes its firewall rules along.
    func applicationWillTerminate(_ notification: Notification) {
        environment.network.stop()
    }

    /// Opening guBOX again (Finder, Spotlight) brings the dashboard back.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        environment.dashboard.show()
        return true
    }
}

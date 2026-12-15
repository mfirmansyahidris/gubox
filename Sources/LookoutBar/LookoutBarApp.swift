import AppKit
import LookoutKit

/// Menu bar helper. Runs without a Dock icon and without SwiftUI, so the part of
/// Lookout that is always running stays small.
@main
@MainActor
enum LookoutBarApp {
    static func main() {
        let app = NSApplication.shared
        let delegate = BarAppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
        _ = delegate
    }
}

@MainActor
final class BarAppDelegate: NSObject, NSApplicationDelegate {
    private let settings = AppSettings()
    private let monitor = SystemMonitor()
    private lazy var statusItem = StatusItemController(settings: settings, monitor: monitor)
    private var observers: [NSObjectProtocol] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        settings.applyAppearance()

        ObservationLoop.run { [weak self] in
            guard let self else { return }
            self.monitor.interval = self.settings.refreshInterval.duration
        }
        monitor.start()
        statusItem.install()

        observers = [
            LookoutMessage.settingsChanged.observe { [weak self] _ in self?.settings.reload() },
            LookoutMessage.quitAll.observe { _ in NSApp.terminate(nil) }
        ]
    }
}

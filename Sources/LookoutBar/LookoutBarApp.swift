import AppKit
import LookoutCore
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
    private lazy var collapser = MenuBarCollapser(settings: settings) { [weak self] in
        self?.statusItem.ownItemFrames ?? []
    }
    private var observers: [NSObjectProtocol] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        settings.applyAppearance()

        ObservationLoop.run { [weak self] in
            guard let self else { return }
            self.monitor.interval = self.settings.refreshInterval.duration
        }
        monitor.start()
        statusItem.onItemsCreated = { [weak self] in self?.collapser.ownItemsRecreated() }
        statusItem.install()
        collapser.install()

        FeatureLoginItem.apply(for: .menuBar)
        startDiskLog()

        observers = [
            LookoutMessage.settingsChanged.observe { [weak self] _ in self?.settings.reload() },
            LookoutMessage.startAtLoginChanged.observe { _ in FeatureLoginItem.apply(for: .menuBar) },
            LookoutMessage.quitAll.observe { _ in NSApp.terminate(nil) }
        ]
    }

    /// Notes what was written to the SSD, for the dashboard's graph per day: macOS keeps
    /// no such history. Twice an hour is enough to tell the days apart.
    private func startDiskLog() {
        let record: @Sendable () -> Void = { DispatchQueue.global(qos: .utility).async { DiskLogStore.record() } }
        record()
        let timer = Timer(timeInterval: 30 * 60, repeats: true) { _ in record() }
        timer.tolerance = 5 * 60
        RunLoop.main.add(timer, forMode: .common)
    }
}

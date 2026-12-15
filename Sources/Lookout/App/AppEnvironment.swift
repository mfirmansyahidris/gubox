import AppKit

/// Composition root: creates the shared models and the AppKit controllers that use them.
@MainActor
final class AppEnvironment {
    let settings = AppSettings()
    let monitor = SystemMonitor()
    let navigator = Navigator()

    private(set) lazy var dashboard = DashboardWindowController(environment: self)
    private(set) lazy var statusItem = StatusItemController(environment: self)

    func start() {
        settings.applyAppearance()

        // Sampling runs for the life of the app because the menu bar item shows live values.
        ObservationLoop.run { [weak self] in
            guard let self else { return }
            self.monitor.interval = self.settings.refreshInterval.duration
        }
        monitor.start()

        statusItem.install()
        dashboard.show()
    }
}

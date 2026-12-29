import AppKit
import GuBoxKit

/// Composition root of the dashboard app. The dashboard runs only while its window is
/// open; each installed feature's helper (the menu bar item, for one) runs on its own,
/// and this app starts the ones that are not running.
@MainActor
final class AppEnvironment {
    let settings = AppSettings()
    let monitor = SystemMonitor()
    let battery = BatteryHistory()
    let navigator = Navigator()
    let features = FeatureCatalog()
    let cleaner = Cleaner()
    let network = NetworkRecorder()
    private(set) lazy var updates = UpdateCenter(features: features)

    private(set) lazy var dashboard = DashboardWindowController(environment: self)
    private(set) lazy var about = AboutWindowController(environment: self)
    private var observers: [NSObjectProtocol] = []

    func start() {
        settings.applyAppearance()

        ObservationLoop.run { [weak self] in
            guard let self else { return }
            self.monitor.interval = self.settings.refreshInterval.duration
        }
        monitor.start()

        observers = [
            GuBoxMessage.showDashboard.observe { [weak self] section in
                if section == GuBoxMessage.suspiciousSection {
                    self?.network.showSuspicious()
                    self?.dashboard.show(section: .network)
                } else {
                    self?.dashboard.show(section: section.flatMap(AppSection.init(rawValue:)))
                }
            },
            GuBoxMessage.settingsChanged.observe { [weak self] _ in self?.settings.reload() },
            GuBoxMessage.quitAll.observe { _ in NSApp.terminate(nil) }
        ]

        Task { await features.startHelpers() }
        dashboard.show(section: Self.requestedSection)
        updates.start()
    }

    /// `--section <name>`, passed by a helper that launched the dashboard.
    private static var requestedSection: AppSection? {
        let arguments = CommandLine.arguments
        guard let index = arguments.firstIndex(of: "--section"), index + 1 < arguments.count else { return nil }
        return AppSection(rawValue: arguments[index + 1])
    }
}

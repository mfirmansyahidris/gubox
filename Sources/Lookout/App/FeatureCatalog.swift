import AppKit
import LookoutKit
import Observation

/// Which features are installed, checked when the dashboard starts and each time it
/// comes to the front (a `brew install` or uninstall may have happened meanwhile).
@MainActor
@Observable
final class FeatureCatalog {
    private(set) var installed: Set<LookoutFeature> = []
    @ObservationIgnored private(set) var loginItems: [LookoutFeature: LoginItem] = [:]
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var hasChecked = false

    init() {
        refresh()
        hasChecked = true
        observers = [
            NotificationCenter.default.addObserver(
                forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
            ) { _ in
                MainActor.assumeIsolated { [weak self] in self?.refresh() }
            },
            LookoutMessage.loginItemChanged.observe { [weak self] _ in
                self?.loginItems.values.forEach { $0.refresh() }
            }
        ]
    }

    func isInstalled(_ feature: LookoutFeature) -> Bool {
        installed.contains(feature)
    }

    func loginItem(for feature: LookoutFeature) -> LoginItem {
        if let item = loginItems[feature] { return item }
        let item = LoginItem(feature: feature)
        loginItems[feature] = item
        return item
    }

    /// Re-reads what is installed. A feature that appeared since the last check (just
    /// installed with Homebrew) has its helper started.
    func refresh() {
        let found = Set(LookoutFeature.allCases.filter(\.isInstalled))
        guard found != installed else { return }
        let added = found.subtracting(installed)
        installed = found
        // At launch, startHelpers() starts everything instead.
        if hasChecked {
            start(added)
        }
    }

    /// Starts the helper of every installed feature that is not running yet.
    func startHelpers() {
        start(installed)
    }

    private func start(_ features: Set<LookoutFeature>) {
        for feature in features where !LookoutProcess.isRunning(feature.bundleID) {
            if let url = feature.appURL {
                LookoutProcess.launch(url)
            }
        }
    }
}

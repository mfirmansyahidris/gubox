import AppKit
import LookoutKit
import Observation

/// Which features are installed, checked when the dashboard starts and each time it
/// comes to the front (a `brew install` or uninstall may have happened meanwhile).
@MainActor
@Observable
final class FeatureCatalog {
    private(set) var installed: Set<LookoutFeature> = []
    /// Accessibility access as each helper last reported it; nil until it reports.
    private(set) var accessibility: [LookoutFeature: Bool] = [:]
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
            },
            LookoutMessage.permissionChanged.observe { [weak self] _ in
                self?.readPermissions()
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
        readPermissions()
        let found = Set(LookoutFeature.allCases.filter(\.isInstalled))
        guard found != installed else { return }
        let added = found.subtracting(installed)
        installed = found
        // At launch, startHelpers() starts everything instead.
        if hasChecked {
            start(added)
        }
    }

    private func readPermissions() {
        var values: [LookoutFeature: Bool] = [:]
        for feature in LookoutFeature.allCases {
            values[feature] = FeaturePermission.isTrusted(feature)
        }
        if values != accessibility {
            accessibility = values
        }
    }

    /// Asks a feature's helper to show macOS's Accessibility prompt, starting it first
    /// if it is not running.
    func requestAccessibility(for feature: LookoutFeature) {
        if !LookoutProcess.isRunning(feature.bundleID), let url = feature.appURL {
            LookoutProcess.launch(url)
            // The helper checks on launch; ask again once it is up.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                LookoutMessage.requestAccessibility.post(to: feature.bundleID)
            }
        } else {
            LookoutMessage.requestAccessibility.post(to: feature.bundleID)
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

import AppKit
import GuBoxKit
import Observation

/// Which features are installed, checked when the dashboard starts and each time it
/// comes to the front (a `brew install` or uninstall may have happened meanwhile).
@MainActor
@Observable
final class FeatureCatalog {
    private(set) var installed: Set<GuBoxFeature> = []
    /// Accessibility access as each helper last reported it; nil until it reports.
    private(set) var accessibility: [GuBoxFeature: Bool] = [:]
    @ObservationIgnored private(set) var loginItems: [GuBoxFeature: LoginItem] = [:]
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
            GuBoxMessage.loginItemChanged.observe { [weak self] _ in
                self?.loginItems.values.forEach { $0.refresh() }
            },
            GuBoxMessage.permissionChanged.observe { [weak self] _ in
                self?.readPermissions()
            }
        ]
    }

    func isInstalled(_ feature: GuBoxFeature) -> Bool {
        installed.contains(feature)
    }

    func loginItem(for feature: GuBoxFeature) -> LoginItem {
        if let item = loginItems[feature] { return item }
        let item = LoginItem(feature: feature)
        loginItems[feature] = item
        return item
    }

    /// Re-reads what is installed. A feature that appeared since the last check (just
    /// installed with Homebrew) has its helper started.
    func refresh() {
        readPermissions()
        let found = Set(GuBoxFeature.allCases.filter(\.isInstalled))
        guard found != installed else { return }
        let added = found.subtracting(installed)
        installed = found
        // At launch, startHelpers() starts everything instead.
        if hasChecked {
            start(added)
        }
    }

    private func readPermissions() {
        var values: [GuBoxFeature: Bool] = [:]
        for feature in GuBoxFeature.allCases {
            values[feature] = FeaturePermission.isTrusted(feature)
        }
        if values != accessibility {
            accessibility = values
        }
    }

    /// Asks a feature's helper to show macOS's Accessibility prompt, starting it first
    /// if it is not running.
    func requestAccessibility(for feature: GuBoxFeature) {
        if !GuBoxProcess.isRunning(feature.bundleID), let url = feature.appURL {
            GuBoxProcess.launch(url)
            // The helper checks on launch; ask again once it is up.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                GuBoxMessage.requestAccessibility.post(to: feature.bundleID)
            }
        } else {
            GuBoxMessage.requestAccessibility.post(to: feature.bundleID)
        }
    }

    /// Starts the helper of every installed feature that is not running yet.
    func startHelpers() {
        start(installed)
    }

    private func start(_ features: Set<GuBoxFeature>) {
        for feature in features where !GuBoxProcess.isRunning(feature.bundleID) {
            if let url = feature.appURL {
                GuBoxProcess.launch(url)
            }
        }
    }
}

import AppKit
import GuBoxKit
import GuBoxUpdate
import Observation

/// Which features are installed, checked when the dashboard starts and each time it
/// comes to the front (one may have been removed meanwhile), and adds the others from the
/// zips inside the dashboard.
@MainActor
@Observable
final class FeatureCatalog {
    private(set) var installed: Set<GuBoxFeature> = []
    /// The feature being added right now.
    private(set) var adding: GuBoxFeature?
    /// Why adding a feature last failed.
    private(set) var addErrors: [GuBoxFeature: String] = [:]
    /// The first time guBOX opens, Overview offers the features instead.
    private(set) var showsWelcome = false
    /// Accessibility access as each helper last reported it; nil until it reports.
    private(set) var accessibility: [GuBoxFeature: Bool] = [:]
    @ObservationIgnored private(set) var loginItems: [GuBoxFeature: LoginItem] = [:]
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var hasChecked = false
    private static let welcomeSeenKey = "welcome.seen"

    init() {
        refresh()
        hasChecked = true
        showsWelcome = installed.isEmpty && GuBoxFeature.allCases.contains(where: canAdd)
            && !GuBoxProcess.sharedDefaults.bool(forKey: Self.welcomeSeenKey)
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

    /// False in a build without the feature's zip.
    func canAdd(_ feature: GuBoxFeature) -> Bool {
        package(for: feature) != nil
    }

    private func package(for feature: GuBoxFeature) -> FeaturePackage? {
        FeaturePackage(
            file: feature.package, bundleID: feature.bundleID,
            name: "\(feature.appName).app", dashboard: Bundle.main.bundleURL
        )
    }

    /// Installs the features next to the dashboard, one by one, and starts them.
    func add(_ features: [GuBoxFeature]) async {
        guard adding == nil else { return }
        addErrors = [:]
        for feature in features {
            adding = feature
            do {
                try await package(for: feature)?.install()
                refresh()
            } catch UpdateError.notWritable {
                addErrors[feature] = L10n.Install.errorNotWritable
            } catch {
                addErrors[feature] = L10n.Install.errorFailed(feature.appName)
            }
        }
        adding = nil
        if addErrors.isEmpty {
            closeWelcome()
        }
    }

    func closeWelcome() {
        showsWelcome = false
        GuBoxProcess.sharedDefaults.set(true, forKey: Self.welcomeSeenKey)
    }

    /// Homebrew upgrades replace only the dashboard. The features catch up from the zips
    /// inside the new one; when that fails, the old version stays.
    func updateOutdated() async {
        for feature in GuBoxFeature.allCases {
            guard let package = package(for: feature), package.isOutdated else { continue }
            try? await package.install()
        }
    }

    /// Re-reads what is installed. A feature that appeared since the last check (just
    /// added) has its helper started.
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

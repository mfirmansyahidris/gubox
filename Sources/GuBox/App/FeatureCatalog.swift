import AppKit
import GuBoxKit
import Observation

/// Which features the user added, and adds or removes them. They are all inside the
/// dashboard, so adding one only turns it on.
@MainActor
@Observable
final class FeatureCatalog {
    private(set) var installed: Set<GuBoxFeature> = []
    private(set) var pages: Set<GuBoxPage> = []
    /// Why adding a feature last failed.
    private(set) var addErrors: [AppSection: String] = [:]
    /// The first time guBOX opens, Overview offers the features instead.
    private(set) var showsWelcome = false
    /// Accessibility access as each helper last reported it; nil until it reports.
    private(set) var accessibility: [GuBoxFeature: Bool] = [:]
    @ObservationIgnored private(set) var loginItems: [GuBoxFeature: LoginItem] = [:]
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var hasChecked = false
    private static let welcomeSeenKey = "welcome.seen"

    init() {
        for feature in GuBoxFeature.allCases where feature.oldCopy != nil { feature.isAdded = true }
        refresh()
        hasChecked = true
        showsWelcome = installed.isEmpty && pages.isEmpty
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

    /// False in a build without the feature.
    func canAdd(_ section: AppSection) -> Bool {
        section.feature.map { $0.appURL != nil } ?? true
    }

    /// The disk image, and the hidden copy macOS runs a download from until it is moved, are
    /// read-only and go away again, with the features in them.
    private static var isInPlace: Bool {
        (try? Bundle.main.bundleURL.resourceValues(forKeys: [.volumeIsReadOnlyKey]))?.volumeIsReadOnly != true
    }

    /// Turns the features on and starts them.
    func add(_ sections: [AppSection]) {
        guard Self.isInPlace else {
            addErrors = Dictionary(uniqueKeysWithValues: sections.map { ($0, L10n.Install.errorNotWritable) })
            return
        }
        addErrors = [:]
        sections.compactMap(\.feature).forEach { $0.isAdded = true }
        for page in sections.compactMap(\.page) {
            // MCP always starts switched off, also when it is added again.
            if page == .agent { AgentAccess.set(false) }
            page.setAdded(true)
        }
        refresh()
        closeWelcome()
    }

    /// Turns a feature off. It is listed under "Not installed" then; when it does not quit, it stays.
    func remove(_ feature: GuBoxFeature) async {
        try? await Uninstaller.remove(feature)
        refresh()
    }

    /// The same for a page. MCP also leaves the agents it was added to.
    func remove(_ page: GuBoxPage) async {
        page.setAdded(false)
        refresh()
        guard page == .agent else { return }
        AgentAccess.set(false)
        GuBoxMessage.agentChanged.post()
        await AgentRegistration.removeOwn()
    }

    /// Takes Voice off with everything it was given. False when something is still there.
    func uninstallVoice() async -> Bool {
        let isDone = (try? await Uninstaller.uninstallVoice()) != nil
        refresh()
        return isDone
    }

    func closeWelcome() {
        showsWelcome = false
        GuBoxProcess.sharedDefaults.set(true, forKey: Self.welcomeSeenKey)
    }

    /// Re-reads what is installed. A feature that appeared since the last check (just
    /// added) has its helper started.
    func refresh() {
        readPermissions()
        let foundPages = Set(GuBoxPage.allCases.filter { $0.isAdded() })
        if foundPages != pages { pages = foundPages }
        let found = Set(GuBoxFeature.allCases.filter(\.isInstalled))
        guard found != installed else { return }
        let added = found.subtracting(installed)
        installed = found
        if hasChecked { GuBoxMessage.agentChanged.post() }
        // At launch, startHelpers() starts everything instead.
        if hasChecked {
            Task { await start(added) }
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

    /// Starts the helper of every installed feature that is not running yet, after clearing
    /// away what guBOX 0.1.0 installed next to itself.
    func startHelpers() async {
        guard Self.isInPlace else { return }
        for feature in GuBoxFeature.allCases {
            try? await Uninstaller.removeOldCopy(of: feature)
        }
        await start(installed)
    }

    private func start(_ features: Set<GuBoxFeature>) async {
        for feature in features { await feature.start() }
    }
}

import AppKit
import ServiceManagement

/// A feature that is added on its own: a small helper app inside the dashboard (`guBOX.app`),
/// which runs once the user has added the feature.
/// Add a case here when a feature gets its own helper app.
public enum GuBoxFeature: String, CaseIterable, Sendable {
    case menuBar
    case scroll
    case island
    case voice
    case android

    public var bundleID: String {
        switch self {
        case .menuBar: GuBoxProcess.menuBarID
        case .scroll: GuBoxProcess.scrollID
        case .island: GuBoxProcess.islandID
        case .voice: GuBoxProcess.voiceID
        case .android: GuBoxProcess.androidID
        }
    }

    /// The `.app` name on disk, without the extension.
    public var appName: String {
        switch self {
        case .menuBar: "guBOX Menu Bar"
        case .scroll: "guBOX Scroll"
        case .island: "guBOX Notch"
        case .voice: "guBOX Voice"
        case .android: "guBOX Android"
        }
    }

    /// "Menu Bar", without "guBOX".
    public var shortName: String { appName.replacingOccurrences(of: "guBOX ", with: "") }

    /// The same symbol as in the dashboard's sidebar.
    public var symbol: String {
        switch self {
        case .menuBar: "menubar.rectangle"
        case .scroll: "computermouse"
        case .island: "capsule"
        case .voice: "person.wave.2"
        case .android: "iphone.gen1"
        }
    }

    /// The feature's app, or nil in a dashboard built without it.
    public var appURL: URL? { app(in: GuBoxProcess.dashboardPlace) }

    func app(in dashboard: URL) -> URL? {
        GuBoxProcess.app(
            at: dashboard.appendingPathComponent("Contents/Library/LoginItems/\(appName).app", isDirectory: true),
            bundleID: bundleID
        )
    }

    private var addedKey: String { "feature.\(rawValue).added" }

    /// The user added this feature. Its app is there either way.
    public var isAdded: Bool {
        get { GuBoxProcess.sharedDefaults.bool(forKey: addedKey) }
        nonmutating set { GuBoxProcess.sharedDefaults.set(newValue, forKey: addedKey) }
    }

    public var isInstalled: Bool { isAdded && appURL != nil }

    /// guBOX 0.1.0 installed the features next to itself, as apps of their own.
    public var oldCopy: URL? { oldCopy(besides: GuBoxProcess.dashboardPlace) }

    func oldCopy(besides dashboard: URL) -> URL? {
        GuBoxProcess.app(
            at: dashboard.deletingLastPathComponent().appendingPathComponent("\(appName).app", isDirectory: true),
            bundleID: bundleID
        )
    }

    /// Starts the feature's app, unless it runs already. A copy that runs from elsewhere, or
    /// from before guBOX was replaced by a new version, makes way for this one.
    @MainActor
    public func start() async {
        guard let app = appURL else { return }
        Self.clearQuarantine(of: app)
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
        let others = running.filter { !Self.isCurrent($0, at: app) }
        guard others.count == running.count, await GuBoxProcess.quit(others) else { return }
        GuBoxProcess.launch(app)
    }

    @MainActor
    private static func isCurrent(_ running: NSRunningApplication, at app: URL) -> Bool {
        guard running.bundleURL?.resolvingSymlinksInPath().path == app.resolvingSymlinksInPath().path else { return false }
        // When the file came to this Mac, whatever dates it was built with.
        let arrived = try? app.appendingPathComponent("Contents/Info.plist")
            .resourceValues(forKeys: [.attributeModificationDateKey]).attributeModificationDate
        guard let arrived, let launched = running.launchDate else { return true }
        return launched > arrived
    }

    /// macOS marks everything in a downloaded guBOX, and would block each feature again. The
    /// user already allowed guBOX to open, and this app is part of it.
    private static func clearQuarantine(of app: URL) {
        let mark = "com.apple.quarantine"
        guard getxattr(app.path, mark, nil, 0, 0, XATTR_NOFOLLOW) >= 0 else { return }
        let contents = FileManager.default.enumerator(at: app, includingPropertiesForKeys: nil)
        for case let url as URL in contents ?? .init() {
            removexattr(url.path, mark, XATTR_NOFOLLOW)
        }
        removexattr(app.path, mark, XATTR_NOFOLLOW)
    }
}

/// "Start at login" for a feature's helper. Each helper registers itself
/// (`SMAppService.mainApp`). The dashboard writes the wanted state and asks the helper to
/// apply it; the helper writes back what macOS decided.
public enum FeatureLoginItem {
    public enum Status: String, Sendable {
        case enabled, requiresApproval, disabled
    }

    private static func wantedKey(_ feature: GuBoxFeature) -> String { "loginItem.\(feature.rawValue).wanted" }
    private static func statusKey(_ feature: GuBoxFeature) -> String { "loginItem.\(feature.rawValue).status" }

    /// What the helper last reported, or nil before it ever ran.
    public static func status(of feature: GuBoxFeature) -> Status? {
        GuBoxProcess.sharedDefaults.string(forKey: statusKey(feature)).flatMap(Status.init(rawValue:))
    }

    /// Nil when it was never set.
    static func isWanted(_ feature: GuBoxFeature) -> Bool? {
        GuBoxProcess.sharedDefaults.object(forKey: wantedKey(feature)) as? Bool
    }

    /// Saves the wanted state without asking the helper to apply it.
    static func keepWish(_ wish: Bool?, for feature: GuBoxFeature) {
        GuBoxProcess.sharedDefaults.set(wish, forKey: wantedKey(feature))
    }

    /// Called from the dashboard. The helper applies it the next time it runs `apply`.
    public static func setWanted(_ enabled: Bool, for feature: GuBoxFeature) {
        GuBoxProcess.sharedDefaults.set(enabled, forKey: wantedKey(feature))
        GuBoxMessage.startAtLoginChanged.post(to: feature.bundleID)
    }

    /// Called from the helper itself, at launch and when the dashboard asks: registers or
    /// unregisters this app as a login item and reports the result.
    @MainActor
    public static func apply(for feature: GuBoxFeature) {
        let service = SMAppService.mainApp
        if let wanted = isWanted(feature) {
            let registered = service.status == .enabled || service.status == .requiresApproval
            if wanted != registered {
                do {
                    if wanted { try service.register() } else { try service.unregister() }
                } catch {
                    // The status below reflects whatever macOS decided.
                }
            }
        }
        report(for: feature)
    }

    /// Called from the helper itself when guBOX goes to the Trash. The wish stays, for when
    /// guBOX comes back.
    @MainActor
    public static func leave(for feature: GuBoxFeature) {
        try? SMAppService.mainApp.unregister()
        report(for: feature)
    }

    @MainActor
    private static func report(for feature: GuBoxFeature) {
        let status: Status = switch SMAppService.mainApp.status {
        case .enabled: .enabled
        case .requiresApproval: .requiresApproval
        default: .disabled
        }
        GuBoxProcess.sharedDefaults.set(status.rawValue, forKey: statusKey(feature))
        GuBoxMessage.loginItemChanged.post()
    }
}

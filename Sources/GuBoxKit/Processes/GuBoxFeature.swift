import AppKit
import ServiceManagement

/// A feature that is added on its own: a small helper app that the dashboard (`guBOX.app`)
/// carries and installs next to itself. The dashboard finds the installed ones by bundle ID.
/// Add a case here when a feature gets its own helper app.
public enum GuBoxFeature: String, CaseIterable, Sendable {
    case menuBar
    case scroll
    case island

    public var bundleID: String {
        switch self {
        case .menuBar: GuBoxProcess.menuBarID
        case .scroll: GuBoxProcess.scrollID
        case .island: GuBoxProcess.islandID
        }
    }

    /// The `.app` name on disk, without the extension.
    public var appName: String {
        switch self {
        case .menuBar: "guBOX Menu Bar"
        case .scroll: "guBOX Scroll"
        case .island: "guBOX Notch"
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
        }
    }

    /// The zip inside the dashboard that holds this feature (see `Scripts/bundle-app.sh`).
    public var package: String {
        switch self {
        case .menuBar: "gubox-menubar.zip"
        case .scroll: "gubox-scroll.zip"
        case .island: "gubox-notch.zip"
        }
    }

    /// Where the feature is installed, or nil when it is not.
    @MainActor
    public var appURL: URL? {
        GuBoxProcess.appURL(bundleID: bundleID, name: appName)
    }

    @MainActor
    public var isInstalled: Bool { appURL != nil }
}

/// "Start at login" for a feature's helper. Each helper registers itself
/// (`SMAppService.mainApp`), because it is no longer inside the dashboard's bundle.
/// The dashboard writes the wanted state and asks the helper to apply it; the helper
/// writes back what macOS decided.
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
        let defaults = GuBoxProcess.sharedDefaults
        if let wanted = defaults.object(forKey: wantedKey(feature)) as? Bool {
            let registered = service.status == .enabled || service.status == .requiresApproval
            if wanted != registered {
                do {
                    if wanted { try service.register() } else { try service.unregister() }
                } catch {
                    // The status below reflects whatever macOS decided.
                }
            }
        }
        let status: Status = switch service.status {
        case .enabled: .enabled
        case .requiresApproval: .requiresApproval
        default: .disabled
        }
        defaults.set(status.rawValue, forKey: statusKey(feature))
        GuBoxMessage.loginItemChanged.post()
    }
}

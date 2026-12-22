import AppKit
import ServiceManagement

/// A feature that is installed on its own: a small helper app with its own Homebrew cask.
/// The dashboard (`Lookout.app`, cask `lookout`) finds the installed ones by bundle ID
/// and only shows those. Add a case here when a feature gets its own helper app.
public enum LookoutFeature: String, CaseIterable, Sendable {
    case menuBar
    case scroll
    case island

    public var bundleID: String {
        switch self {
        case .menuBar: LookoutProcess.menuBarID
        case .scroll: LookoutProcess.scrollID
        case .island: LookoutProcess.islandID
        }
    }

    /// The `.app` name on disk, without the extension.
    public var appName: String {
        switch self {
        case .menuBar: "Lookout Menu Bar"
        case .scroll: "Lookout Scroll"
        case .island: "Lookout Island"
        }
    }

    /// The Homebrew cask that installs this feature.
    public var cask: String {
        switch self {
        case .menuBar: "lookout-menubar"
        case .scroll: "lookout-scroll"
        case .island: "lookout-island"
        }
    }

    public var installCommand: String {
        "brew install --cask \(LookoutProcess.homebrewTap)/\(cask)"
    }

    /// Where the feature is installed, or nil when it is not.
    @MainActor
    public var appURL: URL? {
        LookoutProcess.appURL(bundleID: bundleID, name: appName)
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

    private static func wantedKey(_ feature: LookoutFeature) -> String { "loginItem.\(feature.rawValue).wanted" }
    private static func statusKey(_ feature: LookoutFeature) -> String { "loginItem.\(feature.rawValue).status" }

    /// What the helper last reported, or nil before it ever ran.
    public static func status(of feature: LookoutFeature) -> Status? {
        LookoutProcess.sharedDefaults.string(forKey: statusKey(feature)).flatMap(Status.init(rawValue:))
    }

    /// Called from the dashboard. The helper applies it the next time it runs `apply`.
    public static func setWanted(_ enabled: Bool, for feature: LookoutFeature) {
        LookoutProcess.sharedDefaults.set(enabled, forKey: wantedKey(feature))
        LookoutMessage.startAtLoginChanged.post(to: feature.bundleID)
    }

    /// Called from the helper itself, at launch and when the dashboard asks: registers or
    /// unregisters this app as a login item and reports the result.
    @MainActor
    public static func apply(for feature: LookoutFeature) {
        let service = SMAppService.mainApp
        let defaults = LookoutProcess.sharedDefaults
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
        LookoutMessage.loginItemChanged.post()
    }
}

import AppKit

/// The separate processes that make up Lookout, and how they find each other.
///
/// Each one is its own app, installed on its own (one Homebrew cask each): the
/// dashboard `Lookout.app`, which runs only while its window is open, and one small
/// helper app per feature that keeps running (`LookoutFeature`).
public enum LookoutProcess {
    /// The dashboard and settings app. Its defaults domain holds every setting.
    public static let dashboardID = "io.github.mfirmansyahidris.lookout"
    /// The menu bar helper.
    public static let menuBarID = "io.github.mfirmansyahidris.lookout.bar"
    /// The scroll direction helper.
    public static let scrollID = "io.github.mfirmansyahidris.lookout.scroll"
    /// The Notch helper (named island in the code).
    public static let islandID = "io.github.mfirmansyahidris.lookout.notch"
    /// The Homebrew tap that holds every Lookout cask.
    public static let homebrewTap = "mfirmansyahidris/lookout"

    /// Settings shared by every process: the dashboard's own defaults domain.
    /// UserDefaults is documented as thread-safe.
    nonisolated(unsafe) public static let sharedDefaults: UserDefaults = {
        if Bundle.main.bundleIdentifier == dashboardID {
            return .standard
        }
        return UserDefaults(suiteName: dashboardID) ?? .standard
    }()

    /// The installed app with this bundle ID. The folder this app runs from is checked
    /// first (`/Applications`, or `build/` during development), then Launch Services.
    /// Copies in the Trash do not count.
    @MainActor
    public static func appURL(bundleID: String, name: String) -> URL? {
        let sibling = Bundle.main.bundleURL
            .deletingLastPathComponent()
            .appendingPathComponent("\(name).app", isDirectory: true)
        if Bundle(url: sibling)?.bundleIdentifier == bundleID {
            return sibling
        }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID),
              !url.path.contains("/.Trash/"),
              FileManager.default.fileExists(atPath: url.path) else { return nil }
        return url
    }

    /// The dashboard app, wherever it is installed.
    @MainActor
    public static var dashboardURL: URL? {
        appURL(bundleID: dashboardID, name: "Lookout")
    }

    public static func isRunning(_ bundleID: String) -> Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty
    }

    /// Starts an app in the background without stealing focus.
    @MainActor
    public static func launch(_ url: URL, arguments: [String] = [], activates: Bool = false) {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = activates
        configuration.addsToRecentItems = false
        configuration.arguments = arguments
        NSWorkspace.shared.openApplication(at: url, configuration: configuration)
    }
}

/// Small messages between Lookout processes, sent as distributed notifications.
/// They carry at most one short argument (a section name) and can be meant for one
/// process only; settings themselves travel through `LookoutProcess.sharedDefaults`.
public enum LookoutMessage: String, Sendable {
    /// The dashboard changed a setting; helpers reload theirs.
    case settingsChanged
    /// A helper asks the dashboard to show itself, optionally at a section.
    case showDashboard
    /// Quit every Lookout process.
    case quitAll
    /// The dashboard changed a feature's "start at login"; that feature's helper applies it.
    case startAtLoginChanged
    /// A helper reported its login item status.
    case loginItemChanged
    /// The dashboard asks a feature's helper to request Accessibility access.
    case requestAccessibility
    /// A helper reported a change in its permissions.
    case permissionChanged
    /// The dashboard asks the island helper to open or close the island, to try settings.
    case toggleIsland
    /// The dashboard asks the island helper to show a sample alert; the section names it.
    case previewAlert

    private static let sectionKey = "section"
    private static let targetKey = "target"

    private var name: Notification.Name {
        Notification.Name("\(LookoutProcess.dashboardID).\(rawValue)")
    }

    /// `target`: the bundle ID of the only process meant to act on it.
    public func post(section: String? = nil, to target: String? = nil) {
        var userInfo: [String: String] = [:]
        userInfo[Self.sectionKey] = section
        userInfo[Self.targetKey] = target
        DistributedNotificationCenter.default().postNotificationName(
            name,
            object: nil,
            userInfo: userInfo.isEmpty ? nil : userInfo,
            deliverImmediately: true
        )
    }

    /// Calls `handler` on the main actor each time the message arrives. Keep the token.
    public func observe(_ handler: @escaping @MainActor @Sendable (_ section: String?) -> Void) -> NSObjectProtocol {
        DistributedNotificationCenter.default().addObserver(forName: name, object: nil, queue: .main) { note in
            if let target = note.userInfo?[Self.targetKey] as? String, target != Bundle.main.bundleIdentifier {
                return
            }
            let section = note.userInfo?[Self.sectionKey] as? String
            MainActor.assumeIsolated { handler(section) }
        }
    }
}

import AppKit

/// The separate processes that make up Lookout, and how they find each other.
///
/// Each feature that must keep running (the menu bar item today) is its own small
/// app inside `Lookout.app/Contents/Library/LoginItems`. The dashboard is the outer
/// app and runs only while its window is open.
public enum LookoutProcess {
    /// The dashboard and settings app. Its defaults domain holds every setting.
    public static let dashboardID = "io.github.mfirmansyahidris.lookout"
    /// The menu bar helper.
    public static let menuBarID = "io.github.mfirmansyahidris.lookout.bar"

    /// Settings shared by every process: the dashboard's own defaults domain.
    /// UserDefaults is documented as thread-safe.
    nonisolated(unsafe) public static let sharedDefaults: UserDefaults = {
        if Bundle.main.bundleIdentifier == dashboardID {
            return .standard
        }
        return UserDefaults(suiteName: dashboardID) ?? .standard
    }()

    /// `Lookout.app/Contents/Library/LoginItems/<name>.app`, when running from a bundle.
    @MainActor
    public static func helperURL(named name: String) -> URL? {
        let url = Bundle.main.bundleURL
            .appendingPathComponent("Contents/Library/LoginItems", isDirectory: true)
            .appendingPathComponent("\(name).app", isDirectory: true)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    /// The dashboard app: the bundle this helper is embedded in, or wherever it is installed.
    @MainActor
    public static var dashboardURL: URL? {
        // .../Lookout.app/Contents/Library/LoginItems/Helper.app → .../Lookout.app
        var url = Bundle.main.bundleURL
        for _ in 0..<4 { url.deleteLastPathComponent() }
        if Bundle(url: url)?.bundleIdentifier == dashboardID {
            return url
        }
        return NSWorkspace.shared.urlForApplication(withBundleIdentifier: dashboardID)
    }

    public static func isRunning(_ bundleID: String) -> Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty
    }
}

/// Small messages between Lookout processes, sent as distributed notifications.
/// They carry no data beyond a section name; settings themselves travel through
/// `LookoutProcess.sharedDefaults`.
public enum LookoutMessage: String, Sendable {
    /// The dashboard changed a setting; helpers reload theirs.
    case settingsChanged
    /// A helper asks the dashboard to show itself, optionally at a section.
    case showDashboard
    /// Quit every Lookout process.
    case quitAll

    private static let sectionKey = "section"

    private var name: Notification.Name {
        Notification.Name("\(LookoutProcess.dashboardID).\(rawValue)")
    }

    public func post(section: String? = nil) {
        DistributedNotificationCenter.default().postNotificationName(
            name,
            object: nil,
            userInfo: section.map { [Self.sectionKey: $0] },
            deliverImmediately: true
        )
    }

    /// Calls `handler` on the main actor each time the message arrives. Keep the token.
    public func observe(_ handler: @escaping @MainActor @Sendable (_ section: String?) -> Void) -> NSObjectProtocol {
        DistributedNotificationCenter.default().addObserver(forName: name, object: nil, queue: .main) { note in
            let section = note.userInfo?[Self.sectionKey] as? String
            MainActor.assumeIsolated { handler(section) }
        }
    }
}

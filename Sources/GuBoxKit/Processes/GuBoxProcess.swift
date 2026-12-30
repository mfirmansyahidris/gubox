import AppKit

/// The separate processes that make up guBOX, and how they find each other.
///
/// Each one is its own app: the dashboard `guBOX.app`, which runs only while its window
/// is open, and inside it one small helper app per feature that keeps running (`GuBoxFeature`).
public enum GuBoxProcess {
    /// The dashboard and settings app. Its defaults domain holds every setting.
    public static let dashboardID = "io.github.mfirmansyahidris.gubox"
    /// The menu bar helper.
    public static let menuBarID = "io.github.mfirmansyahidris.gubox.bar"
    /// The scroll direction helper.
    public static let scrollID = "io.github.mfirmansyahidris.gubox.scroll"
    /// The Notch helper (named island in the code).
    public static let islandID = "io.github.mfirmansyahidris.gubox.notch"
    /// The Voice helper.
    public static let voiceID = "io.github.mfirmansyahidris.gubox.voice"
    /// The Android helper.
    public static let androidID = "io.github.mfirmansyahidris.gubox.android"

    /// Settings shared by every process: the dashboard's own defaults domain.
    /// UserDefaults is documented as thread-safe.
    nonisolated(unsafe) public static let sharedDefaults: UserDefaults = {
        if Bundle.main.bundleIdentifier == dashboardID {
            return .standard
        }
        return UserDefaults(suiteName: dashboardID) ?? .standard
    }()

    /// Where the dashboard was when this process started: this app itself, or the app this
    /// feature is inside.
    public static let dashboardPlace: URL = {
        let own = Bundle.main.bundleURL
        guard Bundle.main.bundleIdentifier != dashboardID else { return own }
        // guBOX.app/Contents/Library/LoginItems/<feature>.app
        return (0..<4).reduce(own) { url, _ in url.deletingLastPathComponent() }
    }()

    /// The dashboard app, or nil when it is gone from its place.
    public static var dashboardURL: URL? {
        app(at: dashboardPlace, bundleID: dashboardID)
    }

    /// `url` when the app there has this bundle ID. Read from disk: `Bundle` remembers apps
    /// that are gone.
    static func app(at url: URL, bundleID: String) -> URL? {
        let info = NSDictionary(contentsOf: url.appendingPathComponent("Contents/Info.plist"))
        return info?["CFBundleIdentifier"] as? String == bundleID ? url : nil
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

    /// Asks the apps to quit and waits for it. False when one is still running after 8 seconds.
    @MainActor
    static func quit(_ apps: [NSRunningApplication]) async -> Bool {
        apps.forEach { $0.terminate() }
        for attempt in 0..<80 {
            if apps.allSatisfy(\.isTerminated) { return true }
            // It had 5 seconds to quit by itself.
            if attempt == 50 { apps.forEach { $0.forceTerminate() } }
            try? await Task.sleep(for: .milliseconds(100))
        }
        return false
    }
}

/// Small messages between guBOX processes, sent as distributed notifications.
/// They carry at most one short argument (a section name) and can be meant for one
/// process only; settings themselves travel through `GuBoxProcess.sharedDefaults`.
public enum GuBoxMessage: String, Sendable {
    /// The dashboard changed a setting; helpers reload theirs.
    case settingsChanged
    /// A helper asks the dashboard to show itself, optionally at a section.
    case showDashboard
    /// Quit every guBOX process.
    case quitAll
    /// The dashboard changed a feature's "start at login"; that feature's helper applies it.
    case startAtLoginChanged
    /// A helper reported its login item status.
    case loginItemChanged
    /// The dashboard asks a feature's helper to request Accessibility access.
    case requestAccessibility
    /// A helper reported a change in its permissions.
    case permissionChanged
    /// The dashboard asks the island helper to show a sample alert; the section names it.
    case previewAlert
    /// The dashboard asks the Voice helper for something; the section is a `VoiceCommand`.
    case voiceCommand
    /// The Voice helper reported a new `VoiceStatus`.
    case voiceStatusChanged
    /// The dashboard asks the Android helper for something; the section is an `AndroidCommand`.
    case androidCommand
    /// The Android helper reported a new `AndroidStatus`.
    case androidStatusChanged
    /// The Android helper asks the Notch to say that files didn't reach the phone; the section
    /// holds the words and, on the next line, the folder that has them now.
    case androidUnsent
    /// The Notch does.
    case androidUnsentShown
    /// The Android helper asks the Notch to say that something came from the phone; the section
    /// holds the words, the phone's name and the file to show (empty for text), each on its own line.
    case androidArrived
    /// The phone is taking something from the outbox: its id and how much, in percent.
    case androidGiving

    /// The dashboard saw a connection to a reported server; the section holds the program and,
    /// on the next line, the server.
    case suspiciousConnection

    /// The dashboard changed what agents may use; the Notch and the MCP servers read it again.
    case agentChanged

    /// Asks the dashboard for the Network page with only those connections.
    public static let suspiciousSection = "network.suspicious"

    private static let sectionKey = "section"
    private static let targetKey = "target"

    private var name: Notification.Name {
        Notification.Name("\(GuBoxProcess.dashboardID).\(rawValue)")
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

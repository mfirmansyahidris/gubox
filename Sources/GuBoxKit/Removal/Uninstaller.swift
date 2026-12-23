import AppKit

/// Takes guBOX's apps off this Mac: out of Start at login, quit, then moved to the Trash.
/// Nothing is deleted for good.
@MainActor
public enum Uninstaller {
    public struct Failure: Error {
        /// The app that is still there, such as "guBOX Scroll".
        public let app: String
    }

    /// Removes the dashboard and every feature. The app that runs this goes last, and keeps
    /// running from the Trash until it quits.
    public static func uninstallAll(withData: Bool) async throws {
        let own = Bundle.main.bundleIdentifier
        if own != GuBoxProcess.dashboardID { try await removeDashboard() }
        for feature in GuBoxFeature.allCases where feature.bundleID != own { try await remove(feature) }
        try? FileManager.default.removeItem(at: dashboardCopy)
        if own == GuBoxProcess.dashboardID { try await removeDashboard() }
        for feature in GuBoxFeature.allCases where feature.bundleID == own { try await remove(feature) }
        if withData { trashData() }
    }

    /// The copy of the dashboard the Notch helper keeps, to put it back from.
    nonisolated public static var dashboardCopy: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("guBOX Notch/Dashboard copy", isDirectory: true)
    }

    /// Removes a feature. Its settings stay, for when it is added again.
    public static func remove(_ feature: GuBoxFeature) async throws {
        guard let app = feature.appURL else { return }
        await leaveLogin(feature, app: app)
        if Bundle.main.bundleIdentifier != feature.bundleID {
            try await quit(feature.bundleID, name: feature.appName)
        }
        try trash(app, name: feature.appName)
    }

    /// Removes the dashboard, also when it is running from the Trash already.
    private static func removeDashboard() async throws {
        if Bundle.main.bundleIdentifier != GuBoxProcess.dashboardID {
            try await quit(GuBoxProcess.dashboardID, name: "guBOX")
        }
        if let app = GuBoxProcess.dashboardURL {
            try trash(app, name: "guBOX")
        }
    }

    private static var library: URL { FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0] }
    private static var domains: [String] { [GuBoxProcess.dashboardID] + GuBoxFeature.allCases.map(\.bundleID) }

    private static func settingsFile(_ domain: String) -> URL {
        library.appendingPathComponent("Preferences/\(domain).plist")
    }

    /// Moves everything but the settings to the Trash, once the other apps have quit.
    private static func trashData() {
        let settings = domains.map(settingsFile)
        for file in dataFiles(in: library) where !settings.contains(file) && FileManager.default.fileExists(atPath: file.path) {
            try? FileManager.default.trashItem(at: file, resultingItemURL: nil)
        }
    }

    /// The dashboard is on its way out, and must not quit before `finish` is done.
    public private(set) static var isFinishing = false

    /// The end of uninstalling from the dashboard: out of sight at once, gone when all is done.
    public static func finish(withData: Bool) {
        isFinishing = true
        NSApp.windows.forEach { $0.orderOut(nil) }
        NSApp.setActivationPolicy(.accessory)
        Task {
            if withData { await finishData() }
            // Not `terminate`: that waits for open sheets, and saves the window's place again.
            exit(0)
        }
    }

    /// The end of uninstalling with data: moves the settings to the Trash. Call it with no
    /// window left, as those save their place, and then `exit`.
    ///
    /// macOS writes settings to disk up to 10 seconds late, and would make a file that is
    /// already gone again. So this saves a mark and waits for it to reach the file: then
    /// nothing else is on its way.
    public static func finishData() async {
        // Messages still on their way, such as a change of Start at login, save something too.
        try? await Task.sleep(for: .milliseconds(500))
        let mark = UUID().uuidString
        var waiting = domains.filter { !(UserDefaults.standard.persistentDomain(forName: $0) ?? [:]).isEmpty }
        for domain in waiting {
            CFPreferencesSetValue("uninstalled" as CFString, mark as CFString, domain as CFString,
                                  kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        }
        for _ in 0..<200 where !waiting.isEmpty {
            waiting.removeAll { NSDictionary(contentsOf: settingsFile($0))?["uninstalled"] as? String == mark }
            try? await Task.sleep(for: .milliseconds(100))
        }
        for file in domains.map(settingsFile) where FileManager.default.fileExists(atPath: file.path) {
            try? FileManager.default.trashItem(at: file, resultingItemURL: nil)
        }
    }

    /// Everything guBOX saves; the same list as `zap` in `Packaging/gubox.rb`.
    static func dataFiles(in library: URL) -> [URL] {
        let preferences = ([GuBoxProcess.dashboardID] + GuBoxFeature.allCases.map(\.bundleID)).map { "Preferences/\($0).plist" }
        return (["Application Support/guBOX", "Application Support/guBOX Notch",
                 // Made by macOS for the dashboard, the only one that uses the network.
                 "Caches/\(GuBoxProcess.dashboardID)", "HTTPStorages/\(GuBoxProcess.dashboardID)",
                 "Saved Application State/\(GuBoxProcess.dashboardID).savedState"] + preferences)
            .map { library.appendingPathComponent($0) }
    }

    /// Only the feature's own process can take it out of Start at login. The wish itself is
    /// a setting and stays.
    private static func leaveLogin(_ feature: GuBoxFeature, app: URL) async {
        guard let status = FeatureLoginItem.status(of: feature), status != .disabled else { return }
        let wish = FeatureLoginItem.isWanted(feature)
        FeatureLoginItem.setWanted(false, for: feature)
        if Bundle.main.bundleIdentifier == feature.bundleID {
            FeatureLoginItem.apply(for: feature)
        } else {
            if !GuBoxProcess.isRunning(feature.bundleID) { GuBoxProcess.launch(app) }
            for _ in 0..<30 where FeatureLoginItem.status(of: feature) != .disabled {
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
        FeatureLoginItem.keepWish(wish, for: feature)
    }

    private static func quit(_ bundleID: String, name: String) async throws {
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
        running.forEach { $0.terminate() }
        for attempt in 0..<80 {
            if running.allSatisfy(\.isTerminated) { return }
            // It had 5 seconds to quit by itself.
            if attempt == 50 { running.forEach { $0.forceTerminate() } }
            try? await Task.sleep(for: .milliseconds(100))
        }
        throw Failure(app: name)
    }

    private static func trash(_ app: URL, name: String) throws {
        do {
            try FileManager.default.trashItem(at: app, resultingItemURL: nil)
        } catch {
            throw Failure(app: name)
        }
    }
}

import Foundation
import GuBoxKit
import Security

/// A copy of the dashboard for "Put back": macOS lets no app take something out of the
/// Trash without Full Disk Access. On the Mac's disk (APFS) the copy shares its space with
/// the original until that is gone.
enum DashboardCopy {
    /// Not named .app, so macOS does not take it for an installed app.
    private static var copy: URL { Uninstaller.dashboardCopy }

    /// Changes with every build of the app.
    private static func stamp(of app: URL) -> Date? {
        let file = app.appendingPathComponent("Contents/_CodeSignature/CodeResources")
        return (try? FileManager.default.attributesOfItem(atPath: file.path))?[.modificationDate] as? Date
    }

    /// Does nothing when the copy is of this build already. An app that is still being
    /// copied to its place gets a little time to be complete.
    static func save(_ app: URL) async {
        let files = FileManager.default
        let new = copy.appendingPathExtension("new")
        defer { try? files.removeItem(at: new) }
        for _ in 0..<10 {
            if let stamp = stamp(of: app) {
                if stamp == self.stamp(of: copy) { return }
                try? files.createDirectory(at: copy.deletingLastPathComponent(), withIntermediateDirectories: true)
                try? files.removeItem(at: new)
                try? files.copyItem(at: app, to: new)
                if isComplete(new) {
                    try? files.removeItem(at: copy)
                    try? files.moveItem(at: new, to: copy)
                    return
                }
            }
            try? await Task.sleep(for: .seconds(3))
        }
    }

    /// The app's own signature lists every file in it, and each feature inside has its own.
    private static func isComplete(_ app: URL) -> Bool {
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code else { return false }
        return SecStaticCodeCheckValidity(code, SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSCheckNestedCode), nil) == errSecSuccess
    }

    /// Puts the copy in the app's place, complete from the start.
    static func restore(to app: URL) throws {
        let files = FileManager.default
        guard !files.fileExists(atPath: app.path) else { return }
        let staging = try files.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: app.deletingLastPathComponent(), create: true)
        defer { try? files.removeItem(at: staging) }
        let new = staging.appendingPathComponent(app.lastPathComponent, isDirectory: true)
        try files.copyItem(at: copy, to: new)
        try files.moveItem(at: new, to: app)
    }
}

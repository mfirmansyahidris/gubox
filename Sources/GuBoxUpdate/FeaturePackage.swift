import Foundation

/// A feature app zipped inside the dashboard (`Contents/Resources/Features`), always the
/// same version as the dashboard. It goes into the dashboard's folder.
public struct FeaturePackage: Sendable {
    let zip: URL
    let bundleID: String
    let dashboard: URL
    let destination: URL

    /// Nil when the dashboard was built without this feature.
    /// `name`: the app's name on disk, such as "guBOX Notch.app".
    public init?(file: String, bundleID: String, name: String, dashboard: URL) {
        zip = dashboard.appendingPathComponent("Contents/Resources/Features/\(file)")
        guard FileManager.default.fileExists(atPath: zip.path) else { return nil }
        self.bundleID = bundleID
        self.dashboard = dashboard
        destination = dashboard.deletingLastPathComponent().appendingPathComponent(name, isDirectory: true)
    }

    private var installed: InstalledApp? {
        InstalledApp(url: destination).flatMap { $0.bundleID == bundleID ? $0 : nil }
    }

    /// Installed, but older than the dashboard: Homebrew replaces only the dashboard.
    public var isOutdated: Bool {
        guard let installed, let current = InstalledApp(url: dashboard) else { return false }
        return installed.version < current.version
    }

    /// Unpacks the feature and puts it next to the dashboard. An older version quits and is
    /// replaced; anything else with that name stays, and this fails.
    public func install() async throws {
        let files = FileManager.default
        guard files.isWritableFile(atPath: destination.deletingLastPathComponent().path),
              let staging = try? files.url(
                  for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: dashboard, create: true
              )
        else { throw UpdateError.notWritable }
        // Replacing an old version cleans up by itself: a failed one may have its only copy there.
        var update: PreparedUpdate?
        defer {
            if let update { update.cleanUp() } else { try? files.removeItem(at: staging) }
        }

        // The dashboard's signature covers the zip.
        try AppArchive.verifySignature(of: dashboard)
        let unpacked = staging.appendingPathComponent("new", isDirectory: true)
        try files.createDirectory(at: unpacked, withIntermediateDirectories: true)
        try await AppArchive.unpack(zip, into: unpacked)
        let app = unpacked.appendingPathComponent(destination.lastPathComponent, isDirectory: true)
        try AppArchive.verify(app, bundleID: bundleID, version: InstalledApp(url: dashboard)?.version)
        Self.clearQuarantine(of: app)

        if let installed {
            let backup = staging.appendingPathComponent("old.app", isDirectory: true)
            let replacing = PreparedUpdate(
                items: [.init(installed: installed, replacement: app, backup: backup)], staging: staging
            )
            update = replacing
            try await replacing.install()
        } else {
            try files.moveItem(at: app, to: destination)
        }
    }

    /// A downloaded dashboard passes its "downloaded" mark on to what is unpacked from it,
    /// and macOS would block every feature again. The user already allowed the dashboard to
    /// open, and its signature showed that this app is part of it.
    private static func clearQuarantine(of app: URL) {
        let contents = FileManager.default.enumerator(at: app, includingPropertiesForKeys: nil)
        for case let url as URL in contents ?? .init() {
            removexattr(url.path, "com.apple.quarantine", XATTR_NOFOLLOW)
        }
        removexattr(app.path, "com.apple.quarantine", XATTR_NOFOLLOW)
    }
}

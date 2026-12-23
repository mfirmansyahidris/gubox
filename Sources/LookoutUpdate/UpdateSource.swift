import CryptoKit
import Foundation

/// Where releases are published, and the key they must be signed with.
public struct UpdateSource: Sendable {
    let feed: URL
    let publicKey: Curve25519.Signing.PublicKey

    public init(feed: URL, publicKey: Curve25519.Signing.PublicKey) {
        self.feed = feed
        self.publicKey = publicKey
    }

    /// From the app's Info.plist. Nil in builds made without a release key: those never update.
    public init?(info: [String: Any]?) {
        guard let feed = (info?["LookoutUpdateFeed"] as? String).flatMap(URL.init(string:)),
              let key = (info?["LookoutUpdateKey"] as? String).flatMap({ Data(base64Encoded: $0) }),
              let publicKey = try? Curve25519.Signing.PublicKey(rawRepresentation: key)
        else { return nil }
        self.init(feed: feed, publicKey: publicKey)
    }

    /// The latest release, when it is newer than at least one installed app.
    /// `dashboard`: the running app. Only apps in its folder are updated, so a build run
    /// from another folder never touches the ones in /Applications.
    public func check(dashboard: URL) async throws -> AvailableUpdate? {
        let session = Self.makeSession()
        defer { session.finishTasksAndInvalidate() }
        async let manifestData = Self.data(from: feed, in: session)
        async let signature = Self.data(from: feed.appendingPathExtension("sig"), in: session)
        let manifest = try await UpdateManifest(
            verifying: manifestData, signature: signature, publicKey: publicKey
        )
        guard manifest.runs(on: ProcessInfo.processInfo.operatingSystemVersion) else { return nil }
        let targets = AvailableUpdate.outdated(in: manifest, dashboard: dashboard)
        guard !targets.isEmpty else { return nil }
        return AvailableUpdate(manifest: manifest, targets: targets, base: feed.deletingLastPathComponent())
    }

    static func makeSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.timeoutIntervalForRequest = 20
        return URLSession(configuration: configuration)
    }

    private static func data(from url: URL, in session: URLSession) async throws -> Data {
        let (data, response) = try await session.data(from: url)
        try checkStatus(response)
        return data
    }

    static func checkStatus(_ response: URLResponse) throws {
        if let http = response as? HTTPURLResponse, http.statusCode != 200 {
            throw UpdateError.unavailable
        }
    }
}

/// A verified release and the installed apps it replaces.
public struct AvailableUpdate: Sendable {
    public struct Target: Sendable {
        let app: UpdateManifest.App
        public let installed: InstalledApp
    }

    public let manifest: UpdateManifest
    public let targets: [Target]
    let base: URL

    static func outdated(in manifest: UpdateManifest, dashboard: URL) -> [Target] {
        guard let latest = AppVersion(manifest.version) else { return [] }
        let folder = dashboard.deletingLastPathComponent()
        let running = InstalledApp(url: dashboard)
        return manifest.apps.compactMap { app in
            // The dashboard may have been renamed; the others are found by name.
            let installed = app.bundleID == running?.bundleID
                ? running
                : InstalledApp(url: folder.appendingPathComponent(app.name, isDirectory: true))
            guard let installed, installed.bundleID == app.bundleID, installed.version < latest else { return nil }
            return Target(app: app, installed: installed)
        }
    }
}

import CryptoKit
import Foundation

/// What a release contains: `update.json`, published with the zips of every app and
/// signed with the release key (`update.json.sig`). `Scripts/release.sh` writes both.
public struct UpdateManifest: Codable, Equatable, Sendable {
    public struct App: Codable, Equatable, Sendable {
        public let bundleID: String
        /// The bundle's name on disk, such as "Lookout Notch.app".
        public let name: String
        /// The zip's file name, next to the manifest.
        public let file: String
        public let size: Int64
        public let sha256: String

        public init(bundleID: String, name: String, file: String, size: Int64, sha256: String) {
            self.bundleID = bundleID
            self.name = name
            self.file = file
            self.size = size
            self.sha256 = sha256
        }
    }

    public let version: String
    /// The oldest macOS this release runs on.
    public let minimumSystem: String
    /// What changed, one line each.
    public let notes: [String]
    public let apps: [App]

    public init(version: String, minimumSystem: String, notes: [String], apps: [App]) {
        self.version = version
        self.minimumSystem = minimumSystem
        self.notes = notes
        self.apps = apps
    }

    /// Reads a manifest only when `signature` (base64) was made with the release key.
    /// The manifest holds each zip's SHA-256, so this vouches for the downloads too.
    public init(verifying data: Data, signature: Data, publicKey: Curve25519.Signing.PublicKey) throws {
        let text = String(decoding: signature, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        guard let raw = Data(base64Encoded: text), publicKey.isValidSignature(raw, for: data) else {
            throw UpdateError.notAuthentic
        }
        self = try JSONDecoder().decode(UpdateManifest.self, from: data)
        let names = apps.flatMap { [$0.name, $0.file] }
        guard AppVersion(version) != nil, names.allSatisfy(Self.isPlainFileName) else {
            throw UpdateError.notAuthentic
        }
    }

    private static func isPlainFileName(_ name: String) -> Bool {
        !name.isEmpty && !name.hasPrefix(".") && !name.contains("/")
    }

    func runs(on system: OperatingSystemVersion) -> Bool {
        guard let minimum = AppVersion(minimumSystem),
              let current = AppVersion("\(system.majorVersion).\(system.minorVersion).\(system.patchVersion)")
        else { return false }
        return minimum <= current
    }
}

public enum UpdateError: Error, Equatable {
    /// The release is not signed with the release key, or a download does not match it.
    case notAuthentic
    /// The server did not return the file.
    case unavailable
    /// The apps' folder cannot be changed by this user.
    case notWritable
    /// A helper did not quit in time.
    case stillRunning(String)
}

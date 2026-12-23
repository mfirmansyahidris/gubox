import CryptoKit
import Foundation
import Testing
@testable import GuBoxUpdate

@Suite("Versions")
struct AppVersionTests {
    @Test func ordering() throws {
        let v = { (text: String) throws in try #require(AppVersion(text)) }
        #expect(try v("0.1.0") < v("0.2.0"))
        #expect(try v("0.9.0") < v("0.10.0"))
        #expect(try v("1.2") == v("1.2.0"))
        #expect(try !(v("1.0.0") < v("1.0.0")))
    }

    @Test(arguments: ["", "1..2", "v1.0", "1.0-beta", "-1.0"])
    func rejects(_ text: String) {
        #expect(AppVersion(text) == nil)
    }
}

/// Updates made-up apps in a temporary folder, from a release served as local files.
@Suite("Updating")
struct UpdateTests {
    private let folder: URL
    private let apps: URL
    private let release: URL
    private let key = Curve25519.Signing.PrivateKey()
    private let files = FileManager.default
    private var dashboard: URL { apps.appendingPathComponent("Dash.app") }
    private var helper: URL { apps.appendingPathComponent("Helper.app") }
    private var source: UpdateSource {
        UpdateSource(feed: release.appendingPathComponent("update.json"), publicKey: key.publicKey)
    }

    init() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("gubox-update-\(UUID().uuidString)")
        apps = folder.appendingPathComponent("Applications")
        release = folder.appendingPathComponent("release")
        try FileManager.default.createDirectory(at: apps, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: release, withIntermediateDirectories: true)
    }

    private func run(_ tool: String, _ arguments: String...) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        #expect(process.terminationStatus == 0)
    }

    private func makeApp(_ url: URL, id: String, version: String, feature: URL? = nil) throws {
        let macOS = url.appendingPathComponent("Contents/MacOS")
        try files.createDirectory(at: macOS, withIntermediateDirectories: true)
        try files.copyItem(at: URL(fileURLWithPath: "/usr/bin/true"), to: macOS.appendingPathComponent("run"))
        let info = ["CFBundleIdentifier": id, "CFBundleShortVersionString": version, "CFBundleExecutable": "run"]
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
            .write(to: url.appendingPathComponent("Contents/Info.plist"))
        if let feature {
            let folder = url.appendingPathComponent("Contents/Resources/Features")
            try files.createDirectory(at: folder, withIntermediateDirectories: true)
            try run("/usr/bin/ditto", "-c", "-k", "--keepParent", feature.path, folder.appendingPathComponent("helper.zip").path)
        }
        try run("/usr/bin/codesign", "--force", "--sign", "-", url.path)
    }

    /// A dashboard that carries the helper, and the package it finds inside itself.
    private func installDashboard(version: String = "0.2.0", helperID: String = "test.helper") throws -> FeaturePackage {
        let packed = folder.appendingPathComponent("packed/Helper.app")
        try makeApp(packed, id: helperID, version: version)
        try makeApp(dashboard, id: "test.dash", version: version, feature: packed)
        return try #require(package)
    }

    private var package: FeaturePackage? {
        FeaturePackage(file: "helper.zip", bundleID: "test.helper", name: "Helper.app", dashboard: dashboard)
    }

    private func publish(
        version: String = "0.2.0", minimumSystem: String = "14.0", helperID: String = "test.helper",
        signedBy signer: Curve25519.Signing.PrivateKey? = nil
    ) throws {
        var entries: [UpdateManifest.App] = []
        for (name, id) in [("Dash.app", "test.dash"), ("Helper.app", helperID), ("Missing.app", "test.missing")] {
            let app = folder.appendingPathComponent("new/\(name)")
            try makeApp(app, id: id, version: version)
            let zip = release.appendingPathComponent("\(name).zip")
            try run("/usr/bin/ditto", "-c", "-k", "--keepParent", app.path, zip.path)
            let data = try Data(contentsOf: zip)
            entries.append(.init(
                bundleID: name == "Helper.app" ? "test.helper" : id, name: name, file: "\(name).zip",
                size: Int64(data.count),
                sha256: SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
            ))
        }
        let manifest = UpdateManifest(version: version, minimumSystem: minimumSystem, notes: ["New"], apps: entries)
        let data = try JSONEncoder().encode(manifest)
        try data.write(to: release.appendingPathComponent("update.json"))
        try Data((signer ?? key).signature(for: data).base64EncodedString().utf8)
            .write(to: release.appendingPathComponent("update.json.sig"))
    }

    private func installOld() throws {
        try makeApp(dashboard, id: "test.dash", version: "0.1.0")
        try makeApp(helper, id: "test.helper", version: "0.1.0")
    }

    private func versions() -> [String?] {
        [dashboard, helper].map { InstalledApp(url: $0)?.version.description }
    }

    private func cleanUp() {
        try? files.removeItem(at: folder)
    }

    @Test func replacesInstalledAppsOnly() async throws {
        defer { cleanUp() }
        try installOld()
        try publish()
        let update = try #require(try await source.check(dashboard: dashboard))
        #expect(update.targets.map(\.installed.bundleID) == ["test.dash", "test.helper"])
        let prepared = try await update.prepare { _ in }
        #expect(versions() == ["0.1.0", "0.1.0"])
        try await prepared.install()
        #expect(versions() == ["0.2.0", "0.2.0"])
        #expect(!files.fileExists(atPath: apps.appendingPathComponent("Missing.app").path))
        prepared.cleanUp()
        #expect(!files.fileExists(atPath: prepared.staging.path))
        #expect(try await source.check(dashboard: dashboard) == nil)
    }

    @Test func neverGoesBackToAnOlderVersion() async throws {
        defer { cleanUp() }
        try installOld()
        try publish(version: "0.0.9")
        #expect(try await source.check(dashboard: dashboard) == nil)
    }

    @Test func skipsReleasesForANewerSystem() async throws {
        defer { cleanUp() }
        try installOld()
        try publish(minimumSystem: "99.0")
        #expect(try await source.check(dashboard: dashboard) == nil)
    }

    @Test func rejectsAnotherKey() async throws {
        defer { cleanUp() }
        try installOld()
        try publish(signedBy: Curve25519.Signing.PrivateKey())
        await #expect(throws: UpdateError.notAuthentic) { try await source.check(dashboard: dashboard) }
    }

    @Test func rejectsAChangedDownload() async throws {
        defer { cleanUp() }
        try installOld()
        try publish()
        let update = try #require(try await source.check(dashboard: dashboard))
        let zip = release.appendingPathComponent("Helper.app.zip")
        var data = try Data(contentsOf: zip)
        data[data.count / 2] ^= 1
        try data.write(to: zip)
        await #expect(throws: UpdateError.notAuthentic) { _ = try await update.prepare { _ in } }
        #expect(versions() == ["0.1.0", "0.1.0"])
    }

    @Test func rejectsAnotherAppUnderTheSameName() async throws {
        defer { cleanUp() }
        try installOld()
        try publish(helperID: "test.other")
        let update = try #require(try await source.check(dashboard: dashboard))
        await #expect(throws: UpdateError.notAuthentic) { _ = try await update.prepare { _ in } }
    }

    @Test func putsEverythingBackWhenOneAppFails() async throws {
        defer { cleanUp() }
        try installOld()
        try publish()
        let update = try #require(try await source.check(dashboard: dashboard))
        let prepared = try await update.prepare { _ in }
        let last = try #require(prepared.items.last)
        try files.removeItem(at: last.replacement)
        #expect(throws: (any Error).self) { try prepared.swap() }
        #expect(versions() == ["0.1.0", "0.1.0"])
        prepared.cleanUp()
        #expect(versions() == ["0.1.0", "0.1.0"])
    }

    @Test func addsAFeatureFromTheDashboard() async throws {
        defer { cleanUp() }
        let package = try installDashboard()
        try run("/usr/bin/xattr", "-r", "-w", "com.apple.quarantine", "0381;00000000;;", dashboard.path)
        #expect(!package.isOutdated)
        try await package.install()
        #expect(versions() == ["0.2.0", "0.2.0"])
        for path in [helper.path, helper.appendingPathComponent("Contents/MacOS/run").path] {
            #expect(getxattr(path, "com.apple.quarantine", nil, 0, 0, 0) == -1)
        }
        #expect(getxattr(dashboard.path, "com.apple.quarantine", nil, 0, 0, 0) > 0)
    }

    @Test func bringsAnOlderFeatureUpToTheDashboard() async throws {
        defer { cleanUp() }
        let package = try installDashboard()
        try makeApp(helper, id: "test.helper", version: "0.1.0")
        #expect(package.isOutdated)
        try await package.install()
        #expect(versions() == ["0.2.0", "0.2.0"])
        #expect(!package.isOutdated)
    }

    @Test func addsNothingFromAChangedDashboard() async throws {
        defer { cleanUp() }
        let package = try installDashboard()
        let other = folder.appendingPathComponent("other/Helper.app")
        // A valid app by itself, so only the dashboard's signature can tell.
        try makeApp(other, id: "test.helper", version: "0.2.0", feature: dashboard)
        let original = try Data(contentsOf: package.zip)
        try files.removeItem(at: package.zip)
        try run("/usr/bin/ditto", "-c", "-k", "--keepParent", other.path, package.zip.path)
        #expect(try Data(contentsOf: package.zip) != original)
        await #expect(throws: UpdateError.notAuthentic) { try await package.install() }
        #expect(!files.fileExists(atPath: helper.path))
    }

    @Test func leavesAnotherAppWithTheSameNameAlone() async throws {
        defer { cleanUp() }
        let package = try installDashboard()
        try makeApp(helper, id: "test.other", version: "0.1.0")
        #expect(!package.isOutdated)
        await #expect(throws: (any Error).self) { try await package.install() }
        #expect(InstalledApp(url: helper)?.bundleID == "test.other")
    }

    @Test func needsAFolderItCanWriteTo() async throws {
        defer { cleanUp() }
        let package = try installDashboard()
        try files.setAttributes([.posixPermissions: 0o555], ofItemAtPath: apps.path)
        await #expect(throws: UpdateError.notWritable) { try await package.install() }
        try files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: apps.path)
    }

    @Test func hasNoPackageInABuildWithoutFeatures() throws {
        defer { cleanUp() }
        try installOld()
        #expect(package == nil)
    }
}

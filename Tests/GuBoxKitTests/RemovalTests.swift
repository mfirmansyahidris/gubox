import Foundation
import Testing
@testable import GuBoxKit

/// Made-up apps in a temporary folder, with a folder called .Trash beside them.
@MainActor
@Suite("Removing guBOX")
final class RemovalTests {
    private let base: URL
    private let app: URL
    private let files = FileManager.default

    init() throws {
        base = FileManager.default.temporaryDirectory.appendingPathComponent("gubox-removal-\(UUID().uuidString)")
        app = base.appendingPathComponent("Applications/Dash.app")
        try makeApp(app)
        try FileManager.default.createDirectory(at: base.appendingPathComponent(".Trash"), withIntermediateDirectories: true)
    }

    deinit { try? FileManager.default.removeItem(at: base) }

    private func makeApp(_ url: URL) throws {
        try FileManager.default.createDirectory(at: url.appendingPathComponent("Contents"), withIntermediateDirectories: true)
        try Data().write(to: url.appendingPathComponent("Contents/Info.plist"))
    }

    /// What the watcher reported during `body` and a moment after it.
    private func events(_ body: () async throws -> Void) async throws -> [String] {
        var events: [String] = []
        let watcher = AppTrashWatcher(app: app, settle: 0.1)
        watcher.onTrashed = { events.append("trashed") }
        watcher.onPresent = { events.append("present") }
        watcher.start()
        try await body()
        try await Task.sleep(for: .milliseconds(400))
        watcher.stop()
        return events
    }

    private func trash() throws {
        try files.moveItem(at: app, to: base.appendingPathComponent(".Trash/\(UUID().uuidString).app"))
    }

    @Test func tellsOnceWhenTrashed() async throws {
        #expect(try await events { try trash() } == ["present", "trashed"])
    }

    @Test func staysQuietForAReplacement() async throws {
        #expect(try await events {
            try files.moveItem(at: app, to: base.appendingPathComponent("old.app"))
            try makeApp(app)
        } == ["present", "present"])
    }

    @Test func staysQuietWhenTheOldCopyGoesToTheTrash() async throws {
        #expect(try await events {
            try trash()
            try makeApp(app)
        } == ["present", "present"])
    }

    @Test func staysQuietWhenDeletedOrMovedElsewhere() async throws {
        #expect(try await events { try files.removeItem(at: app) } == ["present"])
    }

    @Test func followsTheAppAfterItComesBack() async throws {
        #expect(try await events {
            try trash()
            try await Task.sleep(for: .milliseconds(300))
            try makeApp(app)
            try await Task.sleep(for: .milliseconds(300))
            try trash()
        } == ["present", "trashed", "present", "trashed"])
    }

    /// The Finder makes the app's folder first and fills it afterwards.
    @Test func followsAnAppThatIsCopiedSlowly() async throws {
        #expect(try await events {
            try trash()
            try await Task.sleep(for: .milliseconds(300))
            try files.createDirectory(at: app, withIntermediateDirectories: true)
            try await Task.sleep(for: .milliseconds(300))
            try makeApp(app)
            try trash()
        } == ["present", "trashed", "present", "trashed"])
    }

    /// `brew uninstall --zap` and Uninstall in guBOX remove the same files.
    @Test func removesTheSameDataAsHomebrew() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let cask = try String(contentsOf: root.appendingPathComponent("Packaging/gubox.rb"), encoding: .utf8)
        let zapped = cask.matches(of: /"~\/Library\/([^"]+)"/).map { String($0.1) }
        let library = URL(fileURLWithPath: "/Library")
        let ours = Uninstaller.dataFiles(in: library).map { String($0.path.dropFirst("/Library/".count)) }
        #expect(!ours.isEmpty)
        #expect(Set(ours) == Set(zapped))
    }

    @Test func namesTheFeaturesThatStay() {
        #expect(L10n.Removal.stillInstalled(["Notch"]) == "Notch is a separate app and is still installed.")
        #expect(L10n.Removal.stillInstalled(["Menu Bar", "Scroll", "Notch"])
            == "Menu Bar, Scroll and Notch are separate apps and are still installed.")
    }
}

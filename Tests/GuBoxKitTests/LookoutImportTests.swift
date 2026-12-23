import Foundation
import Testing
@testable import GuBoxKit

@Suite("Import from Lookout")
struct LookoutImportTests {
    @Test func copiesSettingsButNotWhatMacOSDecides() {
        let name = "gubox.tests.import.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set("dark", forKey: "settings.appearance")

        LookoutImport.copy([
            "settings.appearance": "light",
            "settings.island.hotkey": true,
            "NSStatusItem Preferred Position lookout.group": 256,
            "loginItem.scroll.wanted": true,
            "loginItem.scroll.status": "enabled",
            "permission.scroll.accessibility": true,
            "island.present.zoomAsked": true,
            "island.nowPlaying.asked": true
        ], to: defaults)

        #expect(defaults.string(forKey: "settings.appearance") == "dark")
        #expect(defaults.bool(forKey: "settings.island.hotkey"))
        #expect(defaults.integer(forKey: "NSStatusItem Preferred Position gubox.group") == 256)
        #expect(defaults.bool(forKey: "loginItem.scroll.wanted"))
        #expect(defaults.object(forKey: "loginItem.scroll.status") == nil)
        #expect(defaults.object(forKey: "permission.scroll.accessibility") == nil)
        #expect(defaults.object(forKey: "island.present.zoomAsked") == nil)
        #expect(defaults.object(forKey: "island.nowPlaying.asked") == nil)
    }

    @Test func copiesTheFolderOnceAndKeepsTheOldOne() throws {
        let files = FileManager.default
        let base = files.temporaryDirectory.appendingPathComponent("gubox-import-\(UUID().uuidString)/Application Support")
        defer { try? files.removeItem(at: base.deletingLastPathComponent()) }
        let old = base.appendingPathComponent("Lookout Notch"), new = base.appendingPathComponent("guBOX Notch")
        try files.createDirectory(at: old.appendingPathComponent("Shelf"), withIntermediateDirectories: true)
        try Data("hi".utf8).write(to: old.appendingPathComponent("Shelf/a.txt"))
        try JSONEncoder().encode([old.appendingPathComponent("Shelf/a.txt").path, "/Users/me/Lookout Notch/b.txt"])
            .write(to: old.appendingPathComponent("shelf.json"))

        LookoutImport.copyFolder("Lookout Notch", to: "guBOX Notch", in: base)
        let paths = try JSONDecoder().decode([String].self, from: Data(contentsOf: new.appendingPathComponent("shelf.json")))
        #expect(paths == [new.appendingPathComponent("Shelf/a.txt").path, "/Users/me/Lookout Notch/b.txt"])
        #expect(files.fileExists(atPath: paths[0]))
        #expect(files.fileExists(atPath: old.appendingPathComponent("Shelf/a.txt").path))

        try Data("[]".utf8).write(to: new.appendingPathComponent("shelf.json"))
        LookoutImport.copyFolder("Lookout Notch", to: "guBOX Notch", in: base)
        #expect(try String(contentsOf: new.appendingPathComponent("shelf.json"), encoding: .utf8) == "[]")
        #expect(try files.contentsOfDirectory(atPath: base.path).sorted() == ["Lookout Notch", "guBOX Notch"])
    }
}

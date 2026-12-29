import Foundation
import Testing
@testable import GuBoxClean

/// Moves within the made-up home only, and refuses what a test names.
private struct TestMover: FileMover {
    let trash: URL
    var refused: @Sendable (URL) -> Bool = { _ in false }
    var kept: @Sendable (URL) -> Bool = { _ in false }

    func erase(_ url: URL) throws {
        if kept(url) { throw MoveError.failed }
        try SystemMover().erase(url)
    }

    func move(_ url: URL, into folder: URL) throws {
        if refused(url) { throw MoveError.cancelled }
        try FileManager.default.moveItem(at: url, to: folder.appendingPathComponent(url.lastPathComponent))
    }

    func trash(_ url: URL) throws -> URL {
        if refused(trash) { throw MoveError.failed }
        try FileManager.default.createDirectory(at: trash, withIntermediateDirectories: true)
        let place = trash.appendingPathComponent(url.lastPathComponent)
        try FileManager.default.moveItem(at: url, to: place)
        return place
    }
}

@Suite struct RemoverTests {
    private let home: Library
    private let store: URL
    private var trash: URL { home.url.appendingPathComponent("Trash") }

    init() throws {
        home = try Library("Apps/Acme.app/Contents/a", "Library/Caches/com.acme.App/a", "Library/HTTPStorages/com.acme.App/a", "Library/Caches/other/a")
        store = home.url.appendingPathComponent("Store")
    }

    private func remover(refusing refused: @escaping @Sendable (URL) -> Bool = { _ in false }, keeping kept: @escaping @Sendable (URL) -> Bool = { _ in false }) -> Remover {
        Remover(home: home.url, store: store, mover: TestMover(trash: trash, refused: refused, kept: kept))
    }

    private var item: CleanItem {
        CleanItem(name: "Acme", urls: ["Library/Caches/com.acme.App", "Library/HTTPStorages/com.acme.App"].map(home.url.appendingPathComponent),
                  bytes: 16_384, owners: ["com.acme.app"])
    }

    private func remove(_ remover: Remover, running: Set<String> = []) -> Remover.Outcome {
        remover.remove([item], app: home.url.appendingPathComponent("Apps/Acme.app"), name: "Acme", folderName: "Acme, removed by guBOX", running: running)
    }

    @Test func putsEverythingInOneNamedFolder() throws {
        let outcome = remove(remover())
        let folder = "Trash/Acme, removed by guBOX/"
        #expect(outcome.failed.isEmpty && outcome.error == nil)
        #expect(home.has(folder + "Apps/Acme.app/Contents/a"))
        // Two folders of the same name stay apart.
        #expect(home.has(folder + "Library/Caches/com.acme.App/a") && home.has(folder + "Library/HTTPStorages/com.acme.App/a"))
        #expect(!home.has("Apps/Acme.app") && !home.has("Library/Caches/com.acme.App") && home.has("Library/Caches/other/a"))
        #expect(!home.has("Store/Removing"))
        #expect(remover().removals().map(\.name) == ["Acme"])
    }

    @Test func movesOnlyTheChosenFiles() throws {
        try home.add("Library/Application Support/com.acme.App/a")
        try home.add("Library/Preferences/com.acme.App.plist")
        let scanner = CleanScanner(library: home.url.appendingPathComponent("Library"), apps: InstalledApps(apps: []), running: [], readsProtected: false)
        let group = try #require(scanner.scan().first { $0.kind == .leftovers })
        let chosen = group.keeping([home.url.appendingPathComponent("Library/Caches/com.acme.App").path])
        let outcome = remover().remove(InstalledApps(apps: []).stillClean([chosen]), name: "Acme", folderName: "Acme", running: [])
        #expect(outcome.removal?.files.count == 1 && outcome.failed.isEmpty && outcome.removal?.bytes == chosen.bytes)
        #expect(!home.has("Library/Caches/com.acme.App"))
        #expect(home.has("Library/HTTPStorages/com.acme.App/a") && home.has("Library/Application Support/com.acme.App/a") && home.has("Library/Preferences/com.acme.App.plist"))
    }

    @Test func putsEverythingBack() throws {
        let removal = try #require(remove(remover()).removal)
        #expect(remover().restore(removal) == .init())
        #expect(home.has("Apps/Acme.app/Contents/a") && home.has("Library/Caches/com.acme.App/a") && home.has("Library/HTTPStorages/com.acme.App/a"))
        #expect(!home.has("Trash/Acme, removed by guBOX") && !home.has("Store/Removing"))
        #expect(remover().removals().isEmpty)
    }

    @Test func neverReplacesWhatIsThereNow() throws {
        let removal = try #require(remove(remover()).removal)
        try home.add("Library/Caches/com.acme.App/new")
        #expect(remover().restore(removal) == .init(inTheWay: ["com.acme.App"]))
        #expect(home.has("Library/Caches/com.acme.App/new") && !home.has("Library/Caches/com.acme.App/a"))
        // The old one is in the Trash still, and can be put back later.
        #expect(home.has("Trash/Acme, removed by guBOX/Library/Caches/com.acme.App/a") && home.has("Apps/Acme.app/Contents/a"))
        try FileManager.default.removeItem(at: home.url.appendingPathComponent("Library/Caches/com.acme.App"))
        let rest = try #require(remover().removals().first)
        #expect(remover().restore(rest) == .init() && home.has("Library/Caches/com.acme.App/a"))
    }

    @Test func deletesForGoodFromTheTrash() throws {
        // Links in the app lead to what is not its own.
        try FileManager.default.createSymbolicLink(at: home.url.appendingPathComponent("Apps/Acme.app/Contents/link"),
                                                   withDestinationURL: home.url.appendingPathComponent("Library/Caches/other"))
        let removal = try #require(remove(remover()).removal)
        try home.add("Trash/Something else/a")
        #expect(remover().erase(removal) == nil)
        #expect(!home.has("Trash/Acme, removed by guBOX") && !home.has("Apps/Acme.app") && !home.has("Library/Caches/com.acme.App"))
        #expect(home.has("Trash/Something else/a") && home.has("Library/Caches/other/a"))
        #expect(!home.has("Store/Removing") && remover().removals().isEmpty)
    }

    @Test func keepsAnAppThatCannotBeDeletedInTheTrash() throws {
        let removal = try #require(remove(remover()).removal)
        #expect(remover(keeping: { $0.pathExtension == "app" }).erase(removal) == .failed)
        #expect(home.has("Trash/Acme, removed by guBOX/Apps/Acme.app/Contents/a") && !home.has("Store/Removing"))
        // With all its files, so it can be put back as it was.
        #expect(remover().restore(try #require(remover().removals().first)) == .init())
        #expect(home.has("Apps/Acme.app/Contents/a") && home.has("Library/Caches/com.acme.App/a") && home.has("Library/HTTPStorages/com.acme.App/a"))
    }

    @Test func keepsFilesThatCannotBeDeletedInTheTrash() throws {
        let removal = try #require(remove(remover()).removal)
        #expect(remover(keeping: { $0.path.contains("Caches") }).erase(removal) == .failed)
        #expect(home.has("Trash/Acme, removed by guBOX/Library/Caches/com.acme.App/a") && !home.has("Trash/Acme, removed by guBOX/Apps/Acme.app"))
        #expect(remover().removals().map(\.files.count) == [1] && !home.has("Store/Removing"))
    }

    @Test func deletesNothingThatFinderKeeps() throws {
        let removal = try #require(remove(remover()).removal)
        #expect(remover { $0.path.contains("/Trash/") }.erase(removal) == .cancelled)
        #expect(home.has("Trash/Acme, removed by guBOX/Apps/Acme.app/Contents/a") && remover().removals().count == 1)
    }

    @Test func leavesWhatSomeoneAddedToTheFolder() throws {
        let removal = try #require(remove(remover()).removal)
        try home.add("Trash/Acme, removed by guBOX/mine")
        #expect(remover().erase(removal) == nil)
        #expect(home.has("Trash/Acme, removed by guBOX/mine") && !home.has("Trash/Acme, removed by guBOX/Apps/Acme.app") && !home.has("Store/Removing"))
    }

    @Test func movesNothingWhenTheAppStays() throws {
        let outcome = remove(remover { $0.pathExtension == "app" })
        #expect(outcome == .init(removal: nil, failed: [], error: .cancelled))
        #expect(home.has("Apps/Acme.app/Contents/a") && home.has("Library/Caches/com.acme.App/a"))
        #expect(!home.has("Store/Removing") && remover().removals().isEmpty)
    }

    @Test func putsAllBackWhenTheTrashRefuses() throws {
        let outcome = remove(remover { $0.lastPathComponent == "Trash" })
        #expect(outcome.removal == nil && outcome.error == .failed)
        #expect(home.has("Apps/Acme.app/Contents/a") && home.has("Library/HTTPStorages/com.acme.App/a"))
        #expect(!home.has("Store/Removing") && remover().removals().isEmpty)
    }

    @Test func saysWhatStayed() throws {
        let outcome = remove(remover { $0.path.contains("Caches") })
        #expect(outcome.failed == ["Acme"] && outcome.removal?.files.count == 2)
        #expect(home.has("Library/Caches/com.acme.App/a"))
    }

    @Test func leavesAnAppOpenedSinceTheScan() throws {
        let outcome = remover().remove([item], name: "Caches", folderName: "Caches", running: ["com.acme.App"])
        #expect(outcome == .init(removal: nil, failed: ["Acme"]))
        #expect(home.has("Library/Caches/com.acme.App/a"))
    }

    @Test func forgetsWhatLeftTheTrash() throws {
        let removal = try #require(remove(remover()).removal)
        try FileManager.default.removeItem(at: trash)
        #expect(remover().removals().isEmpty)
        #expect(remover().restore(removal).error == .failed)
    }

    @Test func canBePutBackAfterGuBoxQuitHalfway() throws {
        let removal = try #require(remove(remover()).removal)
        // As it is when guBOX quits before the Trash: still in its own folder.
        let place = store.appendingPathComponent("Removing/\(removal.id.uuidString)")
        try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
        let folder = place.appendingPathComponent("Acme, removed by guBOX")
        try FileManager.default.moveItem(at: URL(fileURLWithPath: removal.folder), to: folder)
        var cut = removal
        cut.folder = folder.path
        try RemovalLog(file: store.appendingPathComponent("Removed.json"), work: store.appendingPathComponent("Removing")).save(cut)
        let found = try #require(remover().removals().first)
        #expect(remover().restore(found) == .init())
        #expect(home.has("Apps/Acme.app/Contents/a") && !home.has("Store/Removing"))
    }

    @Test func findsAFolderThatWasOnItsWayBack() throws {
        let removal = try #require(remove(remover()).removal)
        // As it is when guBOX quits right after the folder left the Trash: the list says Trash.
        let place = store.appendingPathComponent("Removing/\(removal.id.uuidString)")
        try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
        try FileManager.default.moveItem(at: URL(fileURLWithPath: removal.folder), to: place.appendingPathComponent("Acme, removed by guBOX"))
        let found = try #require(remover().removals().first)
        #expect(remover().restore(found) == .init())
        #expect(home.has("Apps/Acme.app/Contents/a") && home.has("Library/Caches/com.acme.App/a") && !home.has("Store/Removing"))
    }

    @Test func movesOnlyWhatIsInsideALibraryFolder() throws {
        try home.add("Documents/a")
        try home.add("Library/Caches/com.apple.Safari/a")
        try FileManager.default.createSymbolicLink(at: home.url.appendingPathComponent("Library/Caches/link"), withDestinationURL: home.url.appendingPathComponent("Documents"))
        for path in ["", "Documents", "Documents/a", "Library", "Library/Caches", "Library/Caches/com.apple.Safari", "Library/Caches/link", "Library/Caches/../../Documents"] {
            let item = CleanItem(name: "Wrong", urls: [home.url.appendingPathComponent(path)], bytes: 1, owners: [])
            let outcome = remover().remove([item], name: "Wrong", folderName: "Wrong", running: [])
            #expect(outcome.removal == nil && outcome.failed == ["Wrong"], "\(path)")
        }
        #expect(home.has("Documents/a") && home.has("Library/Caches/com.apple.Safari/a") && home.has("Library/Caches/link/a"))
    }

    @Test func movesSingleFilesOfTheUser() throws {
        try home.add("Downloads/Old/a.dmg")
        try home.add("Documents/.secret/a")
        try home.add("code/a")
        func item(_ path: String) -> CleanItem {
            var item = CleanItem(name: path, urls: [home.url.appendingPathComponent(path)], bytes: 1, owners: [])
            item.isUserFile = true
            return item
        }
        for path in ["Downloads", "Downloads/Old", "Documents/.secret/a", "code/a", "Library/Caches/other/a"] {
            #expect(remover().remove([item(path)], name: "x", folderName: "x", running: []).removal == nil, "\(path)")
        }
        let removal = try #require(remover().remove([item("Downloads/Old/a.dmg")], name: "a.dmg", folderName: "a.dmg, removed", running: []).removal)
        #expect(!home.has("Downloads/Old/a.dmg") && home.has("Trash/a.dmg, removed/Downloads/Old/a.dmg"))
        #expect(remover().restore(removal) == .init() && home.has("Downloads/Old/a.dmg"))
    }

    @Test func keepsSlashesOutOfTheFolderName() throws {
        let outcome = remover().remove([item], name: "A/B", folderName: "A/B: x", running: [])
        #expect(outcome.removal != nil && home.has("Trash/A-B- x/Library/Caches/com.acme.App/a"))
    }
}

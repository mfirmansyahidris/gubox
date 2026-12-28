import Foundation
import Testing
@testable import GuBoxClean

private struct StubbornMover: FileMover {
    func move(_ url: URL, into folder: URL) throws { throw MoveError.failed }
    func trash(_ url: URL) throws -> URL { throw MoveError.failed }
    func erase(_ url: URL) throws {
        if url.pathExtension == "app" { throw MoveError.failed }
        try SystemMover().erase(url)
    }
}

@Suite struct TrashReviewTests {
    private let slack = InstalledApps.App(id: "com.slack.Slack", name: "Slack", url: URL(fileURLWithPath: "/Applications/Slack.app"))
    private let later = Date().addingTimeInterval(40 * 86_400)

    private func review(_ home: Library, removals: [Removal] = [], now: Date = Date()) -> TrashReview {
        TrashReview(home: home.url, apps: InstalledApps(apps: [slack]), own: "io.github.me.gubox", removals: removals, now: now)
    }

    private func reasons(_ home: Library, removals: [Removal] = [], now: Date = Date()) throws -> [String: TrashItem.Reason] {
        let items = try #require(review(home, removals: removals, now: now).scan())
        return Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.reason) })
    }

    private func addApp(_ home: Library, _ name: String, id: String) throws {
        try home.add(".Trash/\(name).app/Contents/a")
        try (["CFBundleIdentifier": id] as NSDictionary).write(to: home.url.appendingPathComponent(".Trash/\(name).app/Contents/Info.plist"))
    }

    /// Unlike any other file in the test.
    private func addUnique(_ home: Library, _ file: String) throws {
        try home.add(file)
        try Data(file.utf8).write(to: home.url.appendingPathComponent(file))
    }

    @Test func suggestsAFileThatIsStillElsewhere() throws {
        let home = try Library(".Trash/copy.pdf", "Documents/Work/a.pdf")
        try addUnique(home, ".Trash/only.pdf")
        let found = try reasons(home)
        #expect(found["copy.pdf"] == .copy(of: home.url.appendingPathComponent("Documents/Work/a.pdf")))
        #expect(found["only.pdf"] == .onlyOne)
    }

    @Test func twoCopiesInTheTrashAreNotSafe() throws {
        #expect(try reasons(Library(".Trash/a.pdf", ".Trash/b.pdf")) == ["a.pdf": .onlyOne, "b.pdf": .onlyOne])
    }

    @Test func knowsTheAppOfAnInstaller() throws {
        let home = try Library()
        for name in ["Slack-4.35.131-macOS.dmg", "slack.pkg", "Licensed Tool 2.dmg", "Slack notes.txt"] { try addUnique(home, ".Trash/" + name) }
        #expect(try reasons(home) == ["Slack-4.35.131-macOS.dmg": .installer(app: "Slack"), "slack.pkg": .installer(app: "Slack"),
                                      "Licensed Tool 2.dmg": .onlyOne, "Slack notes.txt": .onlyOne])
    }

    @Test func suggestsAppsOnceTheyAreNotMissed() throws {
        let home = try Library()
        try addApp(home, "Slack old", id: "com.slack.Slack")
        try addApp(home, "Loom", id: "com.loom.desktop")
        try addApp(home, "guBOX", id: "io.github.me.guBOX")
        #expect(try reasons(home) == ["Slack old.app": .installedApp, "Loom.app": .other, "guBOX.app": .other])
        #expect(try reasons(home, now: later) == ["Slack old.app": .installedApp, "Loom.app": .removed, "guBOX.app": .other])
    }

    @Test func looksIntoWhatGuBoxRemoved() throws {
        let home = try Library(".Trash/Loom, removed by guBOX/a", ".Trash/2 files, removed by guBOX/b", ".Trash/iPhone backups, removed by guBOX/c")
        func removal(_ name: String, _ paths: String...) -> Removal {
            Removal(id: UUID(), name: name, date: Date(), bytes: 0, folder: home.url.appendingPathComponent(".Trash/\(name), removed by guBOX").path,
                    files: paths.map { .init(path: $0.hasPrefix("/") ? $0 : home.url.path + "/" + $0, place: "x") })
        }
        let removals = [removal("Loom", "/Applications/Loom.app", "Library/Caches/com.loom.desktop"), removal("2 files", "Downloads/a.mov", "Library/Caches/b"),
                        removal("iPhone backups", "Library/Application Support/MobileSync/Backup/x")]
        #expect(try reasons(home, removals: removals).values.allSatisfy { $0 == .other })
        #expect(try reasons(home, removals: removals, now: later) == [
            "Loom, removed by guBOX": .removed, "2 files, removed by guBOX": .other, "iPhone backups, removed by guBOX": .other
        ])
    }

    @Test func leavesTheUsersFoldersForALook() throws {
        let home = try Library(".Trash/Photos/a", ".Trash/node_modules/a", ".Trash/film.mkv.crdownload", ".Trash/.hidden")
        #expect(try reasons(home, now: later) == ["Photos": .other, "node_modules": .madeAgain, "film.mkv.crdownload": .unfinishedDownload])
    }

    @Test func saysWhenTheTrashIsClosed() throws {
        #expect(review(try Library()).scan() == nil)
    }

    @Test func deletesOnlyWhatWasPicked() throws {
        let home = try Library(".Trash/a/b", ".Trash/c", "Documents/d")
        try FileManager.default.createSymbolicLink(at: home.url.appendingPathComponent(".Trash/a/link"), withDestinationURL: home.url.appendingPathComponent("Documents"))
        let items = try #require(review(home).scan())
        #expect(TrashReview.erase(items.filter { $0.name == "a" }, in: home.url, running: []).isEmpty)
        #expect(!home.has(".Trash/a") && home.has(".Trash/c") && home.has("Documents/d"))
    }

    @Test func leavesWhatChangedSinceTheReview() throws {
        let home = try Library(".Trash/copy", "Documents/kept")
        try addUnique(home, ".Trash/edited")
        try addApp(home, "Open", id: "com.open.app")
        let items = try #require(review(home).scan())
        // The other copy is gone, so this is the only one now.
        try FileManager.default.removeItem(at: home.url.appendingPathComponent("Documents/kept"))
        try Data("new text".utf8).write(to: home.url.appendingPathComponent(".Trash/edited"))
        let stayed = TrashReview.erase(items, in: home.url, running: [home.url.path + "/.Trash/Open.app/Contents/MacOS/Open"])
        #expect(Set(stayed) == ["copy", "edited", "Open.app"])
        #expect(home.has(".Trash/copy") && home.has(".Trash/edited") && home.has(".Trash/Open.app"))
    }

    @Test func neverLeavesTheTrash() throws {
        let home = try Library("Documents/a", ".Trash/b/c")
        for path in ["Documents/a", ".Trash/b/c", ".Trash"] {
            var info = stat()
            let url = home.url.appendingPathComponent(path)
            lstat(url.path, &info)
            let item = TrashItem(reason: .other, bytes: 0, date: Date(), file: UserFile(url: url, info: info))
            #expect(TrashReview.erase([item], in: home.url, running: []).count == 1 && home.has(path))
        }
    }

    @Test func saysWhatMacOSKept() throws {
        let home = try Library(".Trash/A.app/a", ".Trash/b")
        let items = try #require(review(home).scan())
        #expect(TrashReview.erase(items, in: home.url, running: [], mover: StubbornMover()) == ["A.app"])
        #expect(home.has(".Trash/A.app/a") && !home.has(".Trash/b"))
    }
}

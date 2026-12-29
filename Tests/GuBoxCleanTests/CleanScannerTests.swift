import Foundation
import Testing
@testable import GuBoxClean

/// A made-up Library in a temporary folder.
final class Library {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("gubox-clean-\(UUID().uuidString)")

    init(_ files: String...) throws {
        for file in files { try add(file) }
    }

    func add(_ file: String) throws {
        let file = url.appendingPathComponent(file)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(repeating: 1, count: 5_000).write(to: file)
    }

    func has(_ file: String) -> Bool { FileManager.default.fileExists(atPath: url.appendingPathComponent(file).path) }

    func scan(_ apps: InstalledApps = InstalledApps(apps: []), running: Set<String> = [], protected: Bool = false) -> [CleanKind: CleanGroup] {
        let groups = CleanScanner(library: url, apps: apps, running: running, readsProtected: protected).scan()
        return Dictionary(uniqueKeysWithValues: groups.map { ($0.kind, $0) })
    }

    func paths(_ group: CleanGroup?) -> Set<String> {
        Set((group?.items ?? []).flatMap(\.urls).map { String($0.path.dropFirst(url.path.count + 1)) })
    }

    deinit { try? FileManager.default.removeItem(at: url) }
}

private let chrome = InstalledApps.App(id: "com.google.Chrome", name: "Google Chrome")

@Suite struct InstallerAndBackupTests {
    private func scan(_ home: Library, protected: Bool = false) -> [CleanKind: CleanGroup] {
        let groups = CleanScanner(library: home.url.appendingPathComponent("Library"), apps: InstalledApps(apps: []), running: [], readsProtected: protected).scan()
        return Dictionary(uniqueKeysWithValues: groups.map { ($0.kind, $0) })
    }

    @Test func findsOldInstallersOnly() throws {
        let home = try Library("Downloads/Old.dmg", "Downloads/Apps/Old.pkg", "Downloads/New.dmg", "Downloads/Old.pdf", "Documents/Old.dmg")
        let old = Date().addingTimeInterval(-40 * 86_400)
        for path in ["Downloads/Old.dmg", "Downloads/Apps/Old.pkg", "Downloads/Old.pdf", "Documents/Old.dmg"] {
            try FileManager.default.setAttributes([.creationDate: old, .modificationDate: old], ofItemAtPath: home.url.path + "/" + path)
        }
        let group = scan(home)[.installers]
        #expect(home.paths(group) == ["Downloads/Old.dmg", "Downloads/Apps/Old.pkg"])
        #expect(group?.items.contains { !$0.isUserFile } == false)
    }

    @Test func findsBackupsOnlyWithAccess() throws {
        let place = "Library/Application Support/MobileSync/Backup/"
        let home = try Library(place + "0001/data", place + "0002/data")
        try PropertyListSerialization.data(fromPropertyList: ["Device Name": "My iPhone", "Last Backup Date": Date()], format: .xml, options: 0)
            .write(to: home.url.appendingPathComponent(place + "0001/Info.plist"))
        #expect(scan(home)[.backups]?.items.isEmpty == true)
        let found = scan(home, protected: true)
        #expect(found[.backups]?.items.first?.name.hasPrefix("My iPhone, ") == true && found[.backups]?.items.count == 1)
        #expect(found[.leftovers]?.items.isEmpty == true)
    }

}

@Suite struct ChosenFileTests {
    private func leftovers() throws -> (Library, CleanGroup) {
        let library = try Library(
            "Application Support/com.acme.Tool/a", "Application Support/com.acme.Tool/b", "Application Support/com.acme.Tool/c",
            "Caches/com.acme.Tool/a", "Preferences/com.acme.Tool.plist", "Logs/Tool/a"
        )
        return (library, try #require(library.scan()[.leftovers]))
    }

    @Test func knowsTheSizeOfEachFile() throws {
        let item = try #require(try leftovers().1.items.first)
        #expect(item.files.count == 4 && item.files.allSatisfy { $0.bytes > 0 })
        #expect(item.files.reduce(0) { $0 + $1.bytes } == item.bytes)
        #expect(item.files.first?.url.path.hasSuffix("Application Support/com.acme.Tool") == true)
    }

    @Test func keepsOnlyWhatWasChosen() throws {
        let (library, group) = try leftovers()
        let path = library.url.appendingPathComponent("Caches/com.acme.Tool").path
        let kept = group.keeping([path, "/somewhere/else"])
        #expect(library.paths(kept) == ["Caches/com.acme.Tool"])
        #expect(kept.bytes > 0 && kept.bytes < group.bytes && kept.items.first?.owners == ["com.acme.tool"])
        #expect(group.keeping([]).items.isEmpty)
    }

    @Test func neverKeepsFilesOfOpenApps() throws {
        let library = try Library("Caches/com.loom.desktop/a")
        let apps = InstalledApps(apps: [.init(id: "com.loom.desktop", name: "Loom")])
        let group = try #require(library.scan(apps, running: ["com.loom.desktop"])[.caches])
        let kept = group.keeping(Set(group.inUse.flatMap(\.urls).map(\.path)))
        #expect(group.inUse.count == 1 && kept.items.isEmpty && kept.inUse.isEmpty)
    }

    @Test func tellsWhatAFileIsFor() {
        let library = URL(fileURLWithPath: "/Users/me/Library")
        let parts = ["Caches/a", "Logs/a", "Preferences/a.plist", "LaunchAgents/a.plist", "Application Support/a", "WebKit/a"]
            .map { FilePart(library.appendingPathComponent($0), library: library) }
        #expect(parts == [.caches, .logs, .settings, .settings, .data, .data])
        #expect(FilePart(URL(fileURLWithPath: "/Applications/Caches/A.app"), library: library) == .app)
    }
}

@Suite struct LeftoverTests {
    @Test func leavesMacOSFoldersWithAnAppsName() throws {
        let library = try Library("Application Support/com.acme.Music/a", "Preferences/com.acme.Music.plist", "Application Support/Music/a", "Caches/Music/a")
        let found = library.scan()
        #expect(library.paths(found[.leftovers]) == ["Application Support/com.acme.Music", "Preferences/com.acme.Music.plist"])
        #expect(library.paths(found[.caches]).isEmpty)
    }

    @Test func leavesAnAppThatCameBack() throws {
        let library = try Library("Application Support/com.acme.Tool/a", "Preferences/com.acme.Tool.plist", "Caches/CocoaPods/a")
        let groups = Array(library.scan().values)
        #expect(Set(InstalledApps(apps: []).stillClean(groups).map(\.name)) == ["Tool", "CocoaPods"])
        #expect(InstalledApps(apps: [.init(id: "com.acme.Tool", name: "Tool")]).stillClean(groups).map(\.name) == ["CocoaPods"])
    }

    @Test func findsWhatADeletedAppLeft() throws {
        let library = try Library(
            "Application Support/dev.warp.Warp-Stable/db", "Preferences/dev.warp.Warp-Stable.plist",
            "Caches/dev.warp.Warp-Stable.ShipIt/update", "HTTPStorages/dev.warp.Warp-Stable.binarycookies"
        )
        let found = library.scan(InstalledApps(apps: [chrome]))
        #expect(found[.leftovers]?.items.map(\.name) == ["Warp-Stable"])
        #expect(library.paths(found[.leftovers]) == [
            "Application Support/dev.warp.Warp-Stable", "Preferences/dev.warp.Warp-Stable.plist",
            "Caches/dev.warp.Warp-Stable.ShipIt", "HTTPStorages/dev.warp.Warp-Stable.binarycookies"
        ])
        #expect(found[.caches]?.items.isEmpty == true)
    }

    @Test func leavesAnythingUncertain() throws {
        let library = try Library(
            // The app is here, or another one by the same maker.
            "Application Support/com.google.Chrome/a", "Preferences/com.google.Chrome.plist",
            "Application Support/com.google.Earth/a", "Preferences/com.google.Earth.plist",
            // A tool, a shared part, a single trace, macOS itself, and no bundle ID.
            "Caches/org.swift.thing/a", "HTTPStorages/org.swift.thing/a",
            "Preferences/com.breakpad.sender.plist", "Caches/com.breakpad.sender/a",
            "Preferences/com.lonely.App.plist",
            "Preferences/com.apple.Notes.plist", "Application Support/com.apple.Notes/a",
            "Application Support/Photos of 2020/a", "Preferences/My.Own Notes.plist"
        )
        #expect(library.scan(InstalledApps(apps: [chrome]))[.leftovers]?.items.isEmpty == true)
    }

    @Test func leavesAppsElsewhereAndBackgroundTools() throws {
        let library = try Library(
            "Application Support/com.acme.Tool/a", "Preferences/com.acme.Tool.plist",
            "Application Support/org.far.Away/a", "Preferences/org.far.Away.plist"
        )
        let apps = InstalledApps(apps: [], tools: ["com.acme.daemon"], isElsewhere: { $0 == "org.far" })
        #expect(library.scan(apps)[.leftovers]?.items.isEmpty == true)
    }

    @Test func takesTheFolderWithTheAppsPlainNameOnlyWhenNoOtherAppHasIt() throws {
        let library = try Library(
            "Application Support/GatherV2/a", "Logs/GatherV2/a",
            "Caches/com.gather.GatherV2/a", "Preferences/com.gather.GatherV2.plist"
        )
        #expect(library.paths(library.scan()[.leftovers]).contains("Application Support/GatherV2"))
        let other = InstalledApps(apps: [.init(id: "com.other.app", name: "Gather V2")])
        let paths = library.paths(library.scan(other)[.leftovers])
        #expect(paths == ["Caches/com.gather.GatherV2", "Preferences/com.gather.GatherV2.plist"])
    }

    @Test func readsProtectedDataOnlyWithAccess() throws {
        let library = try Library("Containers/com.gone.App/Data/a", "Group Containers/group.com.gone.App/a")
        #expect(library.scan()[.leftovers]?.items.isEmpty == true)
        #expect(library.paths(library.scan(protected: true)[.leftovers])
            == ["Containers/com.gone.App", "Group Containers/group.com.gone.App"])
    }

    @Test func followsNoLinks() throws {
        let library = try Library("Preferences/com.gone.App.plist", "Elsewhere/a")
        try FileManager.default.createDirectory(at: library.url.appendingPathComponent("Application Support"), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(
            at: library.url.appendingPathComponent("Application Support/com.gone.App"),
            withDestinationURL: library.url.appendingPathComponent("Elsewhere"))
        #expect(library.scan()[.leftovers]?.items.isEmpty == true)
    }
}

@Suite struct CacheTests {
    private let apps = InstalledApps(apps: [
        chrome, .init(id: "com.loom.desktop", name: "Loom"), .init(id: "com.jetbrains.goland", name: "GoLand"),
        .init(id: "com.talon-sec.Work", name: "Prisma Access Browser")
    ])

    @Test func putsTheFilesOfOneAppTogether() throws {
        let library = try Library("Caches/com.loom.desktop/a", "Caches/com.loom.desktop.ShipIt/a", "Caches/loom-updater/a")
        let caches = library.scan(apps)[.caches]
        #expect(caches?.items.map(\.name) == ["Loom"])
        #expect(caches?.items.first?.urls.count == 3)
    }

    @Test func looksInsideAMakersFolder() throws {
        let library = try Library("Caches/Google/Chrome/a", "Caches/PAB/Prisma Access Browser/a", "Caches/PAB/Other/a")
        #expect(library.paths(library.scan(apps)[.caches]) == ["Caches/Google/Chrome", "Caches/PAB/Prisma Access Browser"])
    }

    @Test func leavesCodeHistoryMacOSAndUnknownNames() throws {
        let library = try Library(
            "Caches/JetBrains/GoLand2026.2/LocalHistory/a", "Caches/Google/AndroidStudio2026.1/LocalHistory/a",
            "Caches/com.apple.Safari/a", "Caches/GeoServices/a", "Caches/ms-playwright/chromium/a", "Logs/DiagnosticReports/a"
        )
        let found = library.scan(apps)
        #expect(found.values.allSatisfy { $0.items.isEmpty && $0.inUse.isEmpty })
    }

    @Test func leavesOpenAppsAlone() throws {
        let library = try Library("Caches/Google/Chrome/a", "Logs/Google/a", "Caches/com.loom.desktop/a")
        let found = library.scan(apps, running: ["com.google.Chrome.helper"])
        #expect(found[.caches]?.items.map(\.name) == ["Loom"])
        #expect(found[.caches]?.inUse.map(\.name) == ["Google"])
        #expect(found[.logs]?.items.isEmpty == true)
    }

    @Test func developerFilesAreTheirOwnGroup() throws {
        let library = try Library("Developer/Xcode/DerivedData/App/a", "Caches/org.swift.swiftpm/a", "Caches/go-build/a", "Caches/gopls/a")
        let found = library.scan(apps)
        #expect(Set(found[.developer]?.items.map(\.name) ?? []) == ["Xcode builds", "Swift packages", "Go"])
        #expect(found[.caches]?.items.isEmpty == true)
        #expect(library.scan(apps, running: ["com.apple.dt.Xcode"])[.developer]?.items.map(\.name) == ["Go"])
    }
}

@Suite struct BundleIDTests {
    @Test(arguments: [("com.google.Chrome", true), ("us.zoom.xos", true), ("main.kts.compiled.cache", false), ("Cisco.Setup", false),
                      ("com..App", false), ("com.my notes.App", false)])
    func tellsIDsFromOtherNames(_ name: String, _ valid: Bool) { #expect(BundleID.isValid(name) == valid) }

    @Test(arguments: [("com.slack.mac", "Slack"), ("dev.warp.Warp-Stable", "Warp-Stable"), ("com.app.desktop", "Desktop")])
    func namesTheApp(_ id: String, _ name: String) { #expect(BundleID.appName(id) == name) }

    @Test func toldApartOnSharedHosts() {
        #expect(BundleID.maker("io.github.someone.App") == "io.github.someone")
        #expect(BundleID.maker("com.google.Chrome") == "com.google")
    }
}

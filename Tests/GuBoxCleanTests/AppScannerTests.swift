import Foundation
import Testing
@testable import GuBoxClean

@Suite struct AppScannerTests {
    private func list(_ library: Library, _ apps: [(id: String, name: String)], programs: [String] = [], extensions: [String] = [],
                      protected: Bool = false) throws -> [RemovableApp] {
        let known = try apps.map { app -> InstalledApps.App in
            try library.add("Apps/\(app.name).app/Contents/a")
            return .init(id: app.id, name: app.name, url: library.url.appendingPathComponent("Apps/\(app.name).app"))
        }
        let installed = InstalledApps(apps: known, systemPrograms: programs.map { library.url.path + "/Apps/" + $0 }, systemExtensions: extensions)
        return AppScanner(library: library.url, apps: installed, own: "io.github.me.gubox", readsProtected: protected).list()
    }

    private func files(_ library: Library, _ app: RemovableApp?) -> Set<String> {
        Set((app?.files ?? []).map { String($0.url.path.dropFirst(library.url.path.count + 1)) })
    }

    @Test func findsAllFilesOfAnApp() throws {
        let library = try Library(
            "Application Support/Postman/a", "Caches/com.postmanlabs.mac/a", "Caches/com.postmanlabs.mac.ShipIt/a", "Caches/postman-updater/a",
            "Preferences/com.postmanlabs.mac.plist", "HTTPStorages/com.postmanlabs.mac.binarycookies", "Logs/Postman/a",
            "Preferences/com.other.App.plist", "Application Support/Notes/a", "Containers/com.postmanlabs.mac/a"
        )
        let app = try list(library, [("com.postmanlabs.mac", "Postman")]).first
        #expect(files(library, app) == [
            "Application Support/Postman", "Caches/com.postmanlabs.mac", "Caches/com.postmanlabs.mac.ShipIt", "Caches/postman-updater",
            "Preferences/com.postmanlabs.mac.plist", "HTTPStorages/com.postmanlabs.mac.binarycookies", "Logs/Postman"
        ])
        let allowed = try list(library, [("com.postmanlabs.mac", "Postman")], protected: true).first
        #expect(files(library, allowed).contains("Containers/com.postmanlabs.mac"))
    }

    @Test func takesOnlyItsOwnFolderFromItsMaker() throws {
        let library = try Library("Application Support/Google/Chrome/a", "Application Support/Google/Drive/a", "Application Support/Google/Shared/a")
        let apps = try list(library, [("com.google.Chrome", "Google Chrome"), ("com.google.drivefs", "Drive")])
        #expect(files(library, apps.first { $0.id == "com.google.chrome" }) == ["Application Support/Google/Chrome"])
        #expect(files(library, apps.first { $0.id == "com.google.drivefs" }) == ["Application Support/Google/Drive"])
    }

    @Test func leavesWhatAnotherAppCouldOwn() throws {
        let library = try Library(
            "Application Support/Notes/a", "Caches/com.acme.Suite.Writer/a", "Application Support/Work/a", "Application Support/Electron/a")
        let apps = try list(library, [("com.acme.Suite", "Suite"), ("com.acme.Suite.Writer", "Writer"), ("com.a.One", "Notes"), ("com.b.Two", "notes "),
                                      ("com.talon.Work", "Browser")])
        #expect(files(library, apps.first { $0.name == "Writer" }) == ["Caches/com.acme.Suite.Writer"])
        #expect(apps.filter { $0.name != "Writer" }.allSatisfy { $0.files.isEmpty })
    }

    @Test func givesASharedNameToTheAppCalledThat() throws {
        let library = try Library("Application Support/Claude/a", "Caches/com.ajaib/a", "Caches/PAB/Safe Browser/a")
        try library.add("Apps/Claude Helper.app/a")
        let helper = InstalledApps.App(id: "com.c.Handler", name: "Claude Helper", url: library.url.appendingPathComponent("Apps/Claude Helper.app"), otherNames: ["Claude"])
        try library.add("Apps/Claude.app/a")
        let claude = InstalledApps.App(id: "com.c.desktop", name: "Claude", url: library.url.appendingPathComponent("Apps/Claude.app"))
        let found = AppScanner(library: library.url, apps: InstalledApps(apps: [helper, claude]), own: "", readsProtected: false).list()
        #expect(files(library, found.first { $0.name == "Claude" }) == ["Application Support/Claude"])
        #expect(files(library, found.first { $0.name == "Claude Helper" }).isEmpty)
        // An ID of two parts, and a folder under another name.
        let short = try list(library, [("com.ajaib", "Terminal")]).first, inside = try list(library, [("com.t.Work", "Safe Browser")]).first
        #expect(files(library, short) == ["Caches/com.ajaib"])
        #expect(files(library, inside) == ["Caches/PAB/Safe Browser"])
    }

    @Test func leavesMacOSFoldersWithAnAppsName() throws {
        let library = try Library("Application Support/Knowledge/a", "Caches/com.acme.Knowledge/a")
        let app = try list(library, [("com.acme.Knowledge", "Knowledge")]).first
        #expect(files(library, app) == ["Caches/com.acme.Knowledge"])
    }

    @Test func leavesOutMacOSAndGuBoxAndMarksSystemParts() throws {
        let library = try Library()
        let apps = try list(library, [("com.apple.Pages", "Pages"), ("io.github.me.gubox", "guBOX"), ("com.vpn.app", "VPN"), ("com.cam.app", "Cam"), ("com.a.App", "Plain")],
                            programs: ["VPN.app/Contents/Resources/daemon"], extensions: ["com.cam.app.camera"])
        #expect(apps.map(\.name) == ["Cam", "Plain", "VPN"])
        #expect(apps.filter(\.hasSystemParts).map(\.name) == ["Cam", "VPN"])
        #expect(apps.allSatisfy { !$0.mayNeedPassword })
    }

    @Test func measuresAndKnowsWhenItIsOpen() throws {
        let library = try Library("Caches/com.acme.Tool/a", "Application Support/Tool X/a", "Application Support/Tool X/b", "Application Support/Tool X/c")
        let app = try #require(try list(library, [("com.acme.Tool", "Tool X")]).first)
        let installed = AppScanner(library: library.url, apps: InstalledApps(apps: []), own: "", readsProtected: false).measured(app)
        #expect(installed.isMeasured && installed.app.bytes > 0 && installed.bytes == installed.app.bytes + installed.fileBytes)
        #expect(installed.files.map(\.url.lastPathComponent) == ["Tool X", "com.acme.Tool"])
        #expect(installed.isOpen(["com.acme.Tool.helper"]) && !installed.isOpen(["com.acme.Toolbox"]))
    }
}

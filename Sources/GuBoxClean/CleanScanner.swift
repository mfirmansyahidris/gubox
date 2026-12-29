import Foundation

/// Finds what can go in the user's Library. It only reads. When it is not sure whose a file
/// is, it leaves the file out, and it never touches what belongs to macOS.
public struct CleanScanner: Sendable {
    private let library: URL
    private let apps: InstalledApps
    private let running: Set<String>
    /// With Full Disk Access also the data that macOS protects.
    private let readsProtected: Bool

    public init(library: URL, apps: InstalledApps, running: Set<String>, readsProtected: Bool) {
        self.library = library
        self.apps = apps
        self.running = Set(running.map { $0.lowercased() })
        self.readsProtected = readsProtected
    }

    public func scan() -> [CleanGroup] {
        let developer = developerFiles()
        var taken = Set(developer.flatMap(\.urls))
        let leftovers = leftovers(without: taken)
        taken.formUnion(leftovers.flatMap(\.urls))
        let found: [CleanKind: [CleanItem]] = [
            .leftovers: leftovers,
            .logs: appFiles(in: "Logs", without: taken),
            .caches: appFiles(in: "Caches", without: taken),
            .developer: developer,
            .installers: installers(),
            .backups: backups()
        ]
        return CleanKind.allCases.map { group($0, found[$0] ?? []) }
    }

    private func group(_ kind: CleanKind, _ items: [CleanItem]) -> CleanGroup {
        let sized = items.map { item in
            var item = item
            for url in item.urls { item.sizes[url] = FolderSize.bytes(of: url) }
            item.bytes = item.sizes.values.reduce(0, +)
            return item
        }
        .filter { $0.bytes > 0 }
        .sorted { ($1.bytes, $0.name) < ($0.bytes, $1.name) }
        return CleanGroup(
            kind: kind,
            items: sized.filter { !$0.isOpen(running) },
            inUse: sized.filter { $0.isOpen(running) }
        )
    }

    // MARK: - Leftovers

    /// Where apps keep files under their bundle ID.
    static let idFolders = ["Application Support", "Caches", "Preferences", "HTTPStorages", "WebKit",
                                    "Saved Application State"]
    static let protectedFolders = ["Containers", "Group Containers"]

    private func leftovers(without taken: Set<URL>) -> [CleanItem] {
        var places: [String: (folders: Set<String>, urls: [URL])] = [:]
        for folder in Self.idFolders + (readsProtected ? Self.protectedFolders : []) {
            for name in names(in: folder) {
                let url = url(folder, name)
                guard !taken.contains(url), let id = Self.id(in: name) else { continue }
                places[id, default: ([], [])].folders.insert(folder)
                places[id, default: ([], [])].urls.append(url)
            }
        }
        // One place is not enough: command line tools and shared parts use such names too.
        // An app has settings or data, and something next to it. A container is always an app's.
        let gone = places.filter { id, place in
            let isApp = place.folders.contains("Containers") || (place.folders.count >= 2
                && !place.folders.isDisjoint(with: ["Application Support", "Preferences"]))
            return isApp && !BundleID.isShared(id) && apps.isGone(id)
        }
        var items: [String: CleanItem] = [:]
        // Not the parts of an app that is in the list itself.
        for id in gone.keys.sorted() where !gone.keys.contains(where: { id.hasPrefix($0 + ".") }) {
            let word = id.split(separator: ".").last.map(String.init) ?? id
            // With its parts, such as the updater "com.app.ShipIt".
            var urls = places.filter { $0.key == id || $0.key.hasPrefix(id + ".") }.flatMap(\.value.urls).sorted { $0.path < $1.path }
            // The same app's folders under its plain name, when no other app has that name.
            if word.count >= 4, !BundleID.vague.contains(word), !BundleID.isApple(word), apps.named(word).isEmpty, apps.made(by: word).isEmpty {
                for folder in ["Application Support", "Caches", "Logs"] {
                    urls += names(in: folder).filter { $0.lowercased() == word }.map { url(folder, $0) }
                }
            }
            let original = gone[id]?.urls.first.map { Self.bare($0.lastPathComponent) } ?? id
            items.merge(CleanItem(name: BundleID.appName(original), urls: urls, bytes: 0, owners: [id]))
        }
        return Array(items.values)
    }

    /// The bundle ID in a file's name, in lower case, without what macOS adds to it.
    static func id(in name: String) -> String? {
        let id = bare(name)
        return BundleID.isValid(id) && !BundleID.isApple(id) ? id.lowercased() : nil
    }

    static func bare(_ name: String) -> String {
        var name = name
        for ending in [".plist", ".savedState", ".binarycookies"] where name.hasSuffix(ending) {
            name.removeLast(ending.count)
        }
        // "group.com.app" and "A1B2C3D4E5.com.app" in Group Containers.
        let first = name.prefix { $0 != "." }
        if first == "group" || (first.count == 10 && first.allSatisfy { $0.isUppercase || $0.isNumber }) {
            name.removeFirst(min(first.count + 1, name.count))
        }
        return name
    }

    // MARK: - Developer files

    private static let xcode = "com.apple.dt.Xcode"
    /// Tools download or build these again by themselves. Playwright's browsers are not here:
    /// they stay away until someone installs them again.
    private static let developerPlaces: [(name: String, path: String, owners: Set<String>)] = [
        ("Xcode builds", "Developer/Xcode/DerivedData", [xcode]),
        ("Swift packages", "Caches/org.swift.swiftpm", [xcode]),
        ("CocoaPods", "Caches/CocoaPods", []),
        ("Carthage", "Caches/org.carthage.CarthageKit", []),
        ("SwiftLint", "Caches/SwiftLint", []),
        ("Go", "Caches/go-build", []),
        ("Go", "Caches/gopls", []),
        ("Go", "Caches/goimports", []),
        ("Homebrew", "Caches/Homebrew", []),
        ("Homebrew", "Logs/Homebrew", []),
        ("Yarn", "Caches/Yarn", []),
        ("pnpm", "Caches/pnpm", []),
        ("node-gyp", "Caches/node-gyp", []),
        ("TypeScript", "Caches/typescript", []),
        ("pip", "Caches/pip", [])
    ]

    private func developerFiles() -> [CleanItem] {
        var items: [String: CleanItem] = [:]
        for place in Self.developerPlaces {
            let url = library.appendingPathComponent(place.path)
            guard Files.isPlain(url) else { continue }
            items.merge(CleanItem(name: place.name, urls: [url], bytes: 0, owners: Set(place.owners.map { $0.lowercased() })))
        }
        return Array(items.values)
    }

    // MARK: - Installers and backups

    /// Disk images and packages that have been in Downloads for a while.
    private func installers() -> [CleanItem] {
        let limit = Date().addingTimeInterval(-30 * 86_400)
        let found = UserFiles(home: library.deletingLastPathComponent()).scan(in: ["Downloads"], atLeast: 1) { name in
            ["dmg", "pkg", "mpkg", "xip"].contains((name as NSString).pathExtension.lowercased())
        }
        var items: [String: CleanItem] = [:]
        for file in found.files where file.lastPlaced < limit { items.merge(CleanItem(file)) }
        return Array(items.values)
    }

    /// Backups of an iPhone or iPad that Finder made. Only with Full Disk Access.
    private func backups() -> [CleanItem] {
        guard readsProtected else { return [] }
        var items: [String: CleanItem] = [:]
        for url in Files.plain(in: library.appendingPathComponent("Application Support/MobileSync/Backup")) {
            guard let info = NSDictionary(contentsOf: url.appendingPathComponent("Info.plist")) else { continue }
            let device = info["Device Name"] as? String ?? info["Product Name"] as? String ?? url.lastPathComponent
            let date = (info["Last Backup Date"] as? Date).map { ", " + $0.formatted(date: .abbreviated, time: .omitted) } ?? ""
            items.merge(CleanItem(name: device + date, urls: [url], bytes: 0, owners: []))
        }
        return Array(items.values)
    }

    // MARK: - Caches and logs

    private func appFiles(in folder: String, without taken: Set<URL>) -> [CleanItem] {
        var items: [String: CleanItem] = [:]
        for name in names(in: folder) where !BundleID.isApple(name) {
            let url = url(folder, name)
            guard !taken.contains(url), !Self.keepsHistory(url) else { continue }
            for item in files(at: url) where !item.urls.isEmpty { items.merge(item) }
        }
        return Array(items.values)
    }

    private func files(at url: URL) -> [CleanItem] {
        let name = url.lastPathComponent
        if BundleID.isValid(name) {
            let owner = apps.owner(of: name)
            return [CleanItem(name: owner?.name ?? name, urls: [url], bytes: 0, owners: [owner?.id ?? name.lowercased()])]
        }
        // "loom-updater", a downloaded update.
        let plain = name.hasSuffix("-updater") ? String(name.dropLast(8)) : name
        if let app = apps.named(plain).first {
            return [CleanItem(name: app.name, urls: [url], bytes: 0, owners: Set(apps.named(plain).map(\.id)))]
        }
        // A folder with one for each app inside, such as "Google" with "Chrome".
        let made = apps.made(by: name)
        let inside = Files.plain(in: url).filter { !Self.keepsHistory($0) }
        if !made.isEmpty {
            return [CleanItem(name: name, urls: inside, bytes: 0, owners: Set(made.map(\.id)))]
        }
        return inside.compactMap { folder in
            let owners = apps.named(folder.lastPathComponent)
            guard let app = owners.first else { return nil }
            return CleanItem(name: app.name, urls: [folder], bytes: 0, owners: Set(owners.map(\.id)))
        }
    }

    /// JetBrains apps and Android Studio keep the history of the user's own code in Caches.
    private static func keepsHistory(_ url: URL) -> Bool {
        FileManager.default.fileExists(atPath: url.appendingPathComponent("LocalHistory").path)
    }

    // MARK: - Files

    private func url(_ folder: String, _ name: String) -> URL {
        library.appendingPathComponent(folder).appendingPathComponent(name)
    }

    private func names(in folder: String) -> [String] {
        Files.plain(in: library.appendingPathComponent(folder)).map(\.lastPathComponent)
    }
}

enum Files {
    /// What is in a folder, without hidden files and links: those could lead anywhere.
    static func plain(in folder: URL) -> [URL] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return names.filter { !$0.hasPrefix(".") }.sorted().map(folder.appendingPathComponent).filter(isPlain)
    }

    static func isPlain(_ url: URL) -> Bool {
        var info = stat()
        return lstat(url.path, &info) == 0 && info.st_mode & S_IFMT != S_IFLNK
    }
}

extension CleanItem {
    /// One of its apps, or a part of it, is running.
    func isOpen(_ running: Set<String>) -> Bool {
        running.contains { id in owners.contains { id == $0 || id.hasPrefix($0 + ".") } }
    }
}

extension [String: CleanItem] {
    /// Everything of one app is one item.
    fileprivate mutating func merge(_ item: CleanItem) {
        guard var known = self[item.name] else { self[item.name] = item; return }
        known.urls += item.urls.filter { !known.urls.contains($0) }
        known.owners.formUnion(item.owners)
        self[item.name] = known
    }
}

import Foundation

/// An app that can go, with the files it keeps in the user's Library.
public struct RemovableApp: Identifiable, Sendable, Equatable {
    public struct File: Identifiable, Sendable, Equatable {
        public let url: URL
        public internal(set) var bytes: UInt64 = 0
        public var id: String { url.path }
    }

    public let id: String
    public let name: String
    public internal(set) var app: File
    /// The largest first, once measured.
    public internal(set) var files: [File]
    /// Its own uninstaller has to take it away.
    public let hasSystemParts: Bool
    /// It belongs to macOS or another user, so Finder may ask for a password.
    public let mayNeedPassword: Bool
    public internal(set) var isMeasured = false

    public var fileBytes: UInt64 { files.reduce(0) { $0 + $1.bytes } }
    public var bytes: UInt64 { app.bytes + fileBytes }

    public func isOpen(_ running: Set<String>) -> Bool {
        running.contains { $0.lowercased() == id || $0.lowercased().hasPrefix(id + ".") }
    }

    public var item: CleanItem { CleanItem(name: name, urls: files.map(\.url), bytes: fileBytes, owners: [id]) }
}

/// Lists the apps and what is theirs. It only reads, and leaves out a file that another app
/// could own.
public struct AppScanner: Sendable {
    private let library: URL
    private let apps: InstalledApps
    private let own: String
    private let readsProtected: Bool

    /// `own` is guBOX's bundle ID: it has an uninstaller in Settings.
    public init(library: URL, apps: InstalledApps, own: String, readsProtected: Bool) {
        self.library = library
        self.apps = apps
        self.own = own.lowercased()
        self.readsProtected = readsProtected
    }

    /// Quick: no sizes yet. By name.
    public func list() -> [RemovableApp] {
        let files = files()
        return apps.apps.compactMap { app in
            guard let url = app.url, !BundleID.isApple(app.id), app.id != own, Files.isPlain(url), isOnHomeDisk(url) else { return nil }
            // A second copy uses the same files.
            let isOnly = apps.apps.filter { $0.id == app.id }.count == 1
            return RemovableApp(
                id: app.id, name: app.name, app: .init(url: url), files: isOnly ? (files[app.id] ?? []).map { .init(url: $0) } : [],
                hasSystemParts: apps.hasSystemParts(app), mayNeedPassword: !isOwn(url)
            )
        }
        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    public func measured(_ app: RemovableApp) -> RemovableApp {
        var app = app
        app.app.bytes = FolderSize.bytes(of: app.app.url)
        for index in app.files.indices { app.files[index].bytes = FolderSize.bytes(of: app.files[index].url) }
        app.files.sort { ($1.bytes, $0.id) < ($0.bytes, $1.id) }
        app.isMeasured = true
        return app
    }

    /// The files of every app, by its bundle ID.
    private func files() -> [String: [URL]] {
        var found: [String: [URL]] = [:]
        for folder in CleanScanner.idFolders + ["LaunchAgents"] + (readsProtected ? CleanScanner.protectedFolders : []) {
            for url in Files.plain(in: library.appendingPathComponent(folder)) {
                let id = CleanScanner.bare(url.lastPathComponent)
                guard id.contains("."), !BundleID.isApple(id), let owner = apps.owner(of: id) else { continue }
                found[owner.id, default: []].append(url)
            }
        }
        let taken = Set(found.values.joined())
        for folder in ["Application Support", "Caches", "Logs"] {
            for url in Files.plain(in: library.appendingPathComponent(folder)) where !taken.contains(url) && !BundleID.isApple(url.lastPathComponent) {
                for (id, url) in named(url) { found[id, default: []].append(url) }
            }
        }
        return found
    }

    /// The folder itself, or those of apps in their maker's folder ("Google/Chrome").
    private func named(_ url: URL) -> [(String, URL)] {
        let name = url.lastPathComponent
        if let owner = onlyOwner(of: name.hasSuffix("-updater") ? String(name.dropLast(8)) : name) { return [(owner.id, url)] }
        guard apps.named(name).isEmpty else { return [] }
        let made = Set(apps.made(by: name).map(\.id))
        if !made.isEmpty {
            return Files.plain(in: url).compactMap { child in
                onlyOwner(of: child.lastPathComponent).flatMap { made.contains($0.id) ? ($0.id, child) : nil }
            }
        }
        // Any other folder is not opened, only asked for one with the app's full name.
        return apps.apps.compactMap { app in
            let child = url.appendingPathComponent(app.name)
            return Files.isPlain(child) && onlyOwner(of: app.name)?.id == app.id ? (app.id, child) : nil
        }
    }

    /// Of several apps that use a name, the one that is called just that.
    private func onlyOwner(of name: String) -> InstalledApps.App? {
        let owners = apps.named(name)
        let called = owners.count > 1 ? owners.filter { BundleID.plain($0.name) == BundleID.plain(name) } : owners
        return called.count == 1 ? called[0] : nil
    }

    private func isOnHomeDisk(_ url: URL) -> Bool {
        var app = stat(), home = stat()
        return lstat(url.path, &app) == 0 && lstat(library.path, &home) == 0 && app.st_dev == home.st_dev
    }

    private func isOwn(_ url: URL) -> Bool {
        var info = stat()
        return lstat(url.path, &info) == 0 && info.st_uid == getuid()
    }
}

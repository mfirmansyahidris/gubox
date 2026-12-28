import Foundation

/// Something in the Trash, with what speaks for or against deleting it for good.
public struct TrashItem: Identifiable, Sendable, Equatable {
    public enum Reason: Sendable, Equatable {
        /// These can go: it is on this Mac still, or easy to get again.
        case installer(app: String)
        case copy(of: URL)
        case installedApp
        case unfinishedDownload
        case madeAgain
        /// An app, or what guBOX cleaned up, that nobody has missed for a while.
        case removed
        /// These are worth a look first.
        case onlyOne
        case other

        public var isSuggested: Bool { self != .onlyOne && self != .other }
    }

    public let reason: Reason
    public let bytes: UInt64
    /// When it went to the Trash.
    public let date: Date
    let file: UserFile
    /// What it is a copy of, which has to be there still when the copy goes.
    var kept: UserFile?

    public var id: String { file.id }
    public var url: URL { file.url }
    public var name: String { file.name }
}

/// Looks through the Trash. It only reads, and what it suggests is deleted only when the user
/// says so.
public struct TrashReview: Sendable {
    /// Long enough to notice that something is missing.
    static let patience: TimeInterval = 30 * 86_400

    private let home: URL
    private let apps: InstalledApps
    private let own: String
    private let removals: [Removal]
    private let now: Date
    private var trash: URL { home.appendingPathComponent(".Trash") }

    /// `own` is guBOX's bundle ID, and `removals` what it moved to the Trash.
    public init(home: URL, apps: InstalledApps, own: String, removals: [Removal], now: Date = Date()) {
        self.home = home
        self.apps = apps
        self.own = own.lowercased()
        self.removals = removals
        self.now = now
    }

    /// The largest first. Nil when macOS keeps the Trash closed.
    public func scan() -> [TrashItem]? {
        guard (try? FileManager.default.contentsOfDirectory(atPath: trash.path)) != nil else { return nil }
        var infos: [(file: UserFile, isFile: Bool)] = []
        for url in Files.plain(in: trash) {
            var info = stat()
            guard lstat(url.path, &info) == 0 else { continue }
            let isHere = info.st_flags & UserFiles.isInCloud == 0
            infos.append((UserFile(url: url, info: info), info.st_mode & S_IFMT == S_IFREG && info.st_size > 0 && isHere))
        }
        let kept = kept(for: infos.filter(\.isFile).map(\.file))
        guard !Task.isCancelled else { return [] }
        return infos.map { file, isFile in
            let date = (try? file.url.resourceValues(forKeys: [.addedToDirectoryDateKey]))?.addedToDirectoryDate ?? now
            let copy = kept[file.id]
            return TrashItem(reason: copy.map { .copy(of: $0.url) } ?? reason(file, isFile: isFile, date: date),
                             bytes: isFile ? file.bytes : FolderSize.bytes(of: file.url), date: date, file: file, kept: copy)
        }
        .sorted { ($1.bytes, $0.id) < ($0.bytes, $1.id) }
    }

    private func reason(_ file: UserFile, isFile: Bool, date: Date) -> TrashItem.Reason {
        let ending = file.url.pathExtension.lowercased()
        let isOld = now.timeIntervalSince(date) >= Self.patience
        if let removal = removals.first(where: { $0.folder == file.url.path }) {
            return isOld && removal.files.allSatisfy(isEasyToGetAgain) ? .removed : .other
        }
        if ending == "app" {
            let id = (InstalledApps.info(of: file.url)?["CFBundleIdentifier"] as? String)?.lowercased()
            if let id, id != own, apps.apps.contains(where: { $0.id == id && $0.url != nil }) { return .installedApp }
            return isOld && id != own ? .removed : .other
        }
        if Self.installers.contains(ending), let app = installedApp(from: file.name) { return .installer(app: app) }
        if Self.unfinished.contains(ending) { return .unfinishedDownload }
        if !isFile, UserFiles.builds.contains(file.name) { return .madeAgain }
        return isFile ? .onlyOne : .other
    }

    private static let installers: Set<String> = ["dmg", "pkg", "mpkg", "xip"]
    private static let unfinished: Set<String> = ["crdownload", "part", "partial", "download"]

    /// Not a file of the user, and not a backup of a phone, which may be the only one.
    private func isEasyToGetAgain(_ file: Removal.File) -> Bool {
        let ending = (file.path as NSString).pathExtension.lowercased()
        if ending == "app" || Self.installers.contains(ending) { return true }
        let library = home.appendingPathComponent("Library").path + "/"
        return file.path.hasPrefix(library) && !file.path.contains("/MobileSync/")
    }

    /// The app that "Slack-4.35-macOS.dmg" installs, by the words before its version.
    private func installedApp(from name: String) -> String? {
        let words = (name as NSString).deletingPathExtension.split { !$0.isLetter }.map(String.init)
        for count in stride(from: min(words.count, 4), to: 0, by: -1) {
            let found = apps.named(words.prefix(count).joined()).filter { $0.url != nil }
            if found.count == 1 { return found[0].name }
        }
        return nil
    }

    /// The files outside the Trash that hold exactly the same, by the path of those in it.
    private func kept(for files: [UserFile]) -> [String: UserFile] {
        guard !files.isEmpty else { return [:] }
        let others = UserFiles(home: home).scan(atLeast: 1, sizes: Set(files.map(\.size))).files
        let inTrash = Set(files.map(\.id))
        var kept: [String: UserFile] = [:]
        for group in Duplicates.find(in: files + others) {
            let all = [group.kept] + group.copies
            guard let other = all.first(where: { !inTrash.contains($0.id) }) else { continue }
            for file in all where inTrash.contains(file.id) { kept[file.id] = other }
        }
        return kept
    }

    // MARK: - Deleting

    /// Deletes for good what is still as it was found, and returns the names of what stays.
    /// `running` has the paths of the open apps.
    public static func erase(_ items: [TrashItem], in home: URL, running: [String], mover: any FileMover = SystemMover()) -> [String] {
        let trash = home.appendingPathComponent(".Trash")
        return items.filter { item in
            // The last check, whatever the scan says: only something right inside the Trash.
            guard item.url.deletingLastPathComponent().path == trash.path, item.name != "..", item.name != ".", Files.isPlain(item.url),
                  item.file.isUnchanged, item.kept?.isUnchanged ?? true,
                  !running.contains(where: { $0 == item.id || $0.hasPrefix(item.id + "/") }) else { return true }
            return (try? mover.erase(item.url)) == nil
        }
        .map(\.name)
    }
}

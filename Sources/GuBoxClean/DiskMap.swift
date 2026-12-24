import Foundation

/// One line of the disk map.
public struct MapEntry: Identifiable, Sendable, Equatable {
    public enum Kind: Sendable, Equatable {
        case folder, file
        /// All hidden folders of the home folder together.
        case hidden
        /// So many more that are too small for a line.
        case smaller(Int)
    }

    public let kind: Kind
    public let name: String
    public let url: URL?
    /// Nil until measured.
    public internal(set) var bytes: UInt64?
    /// The sizes of what is directly inside, by name, so that opening it takes no time.
    public internal(set) var inside: [String: UInt64] = [:]

    public var id: String { url?.path ?? name }
}

/// What takes the space on the disk, one folder at a time. It only reads.
public struct DiskMap: Sendable {
    public enum Place: Hashable, Sendable {
        case mac, hidden
        case folder(URL)
    }

    private let home: URL
    private let others: [URL]
    private let readsProtected: Bool
    /// More lines than this say little.
    static let lines = 30
    /// A folder with more in it is measured again when it is opened, to save memory.
    private static let most = 500

    /// `others` are places outside the home folder.
    public init(home: URL, others: [String] = ["/Applications", "/Library", "/opt", "/usr/local", "/Users/Shared"], readsProtected: Bool) {
        self.home = home
        self.others = others.map { URL(fileURLWithPath: $0) }
        self.readsProtected = readsProtected
    }

    /// macOS asks the user, or refuses, when an app without Full Disk Access reads these.
    private static let protected: Set<String> = [
        "Containers", "Group Containers", "Daemon Containers", "Mobile Documents", "CloudStorage", "Mail", "Messages", "Safari", "Calendars", "Photos"
    ]

    /// By name, with the sizes that are already known: those `inside` the entry that was opened.
    public func entries(in place: Place, inside: [String: UInt64] = [:]) -> [MapEntry] {
        list(place).map { entry in
            var entry = entry
            entry.bytes = inside[entry.name]
            return entry
        }
    }

    private func list(_ place: Place) -> [MapEntry] {
        switch place {
        case .mac:
            others.filter(Files.isPlain).map { entry($0, name: $0.path == "/Applications" ? "Applications" : $0.path) }
                + children(of: home).map { entry($0) } + [MapEntry(kind: .hidden, name: "", url: nil)]
        case .hidden: hidden.map { entry($0) }
        case .folder(let url): children(of: url, hidden: true).map { entry($0) }
        }
    }

    public func measured(_ entry: MapEntry) -> MapEntry {
        var entry = entry
        let urls = entry.kind == .hidden ? hidden : [entry.url].compactMap { $0 }
        let sizes = urls.map { ($0.lastPathComponent, FolderSize.measure($0, closed: closed, skipsPhotos: !readsProtected)) }
        entry.bytes = sizes.reduce(0) { $0 + $1.1.bytes }
        entry.inside = entry.kind == .hidden ? Dictionary(uniqueKeysWithValues: sizes.map { ($0, $1.bytes) }) : sizes.first?.1.inside ?? [:]
        if entry.inside.count > Self.most { entry.inside = [:] }
        return entry
    }

    /// The largest first, with the small ones added up in the last line.
    public static func sorted(_ entries: [MapEntry]) -> [MapEntry] {
        let sorted = entries.sorted { ($1.bytes ?? 0, $0.name) < ($0.bytes ?? 0, $1.name) }.filter { $0.bytes != 0 }
        guard sorted.count > lines + 1, !sorted.contains(where: { $0.bytes == nil }) else { return sorted }
        let rest = sorted.dropFirst(lines)
        return sorted.prefix(lines) + [MapEntry(kind: .smaller(rest.count), name: "smaller", url: nil, bytes: rest.reduce(0) { $0 + ($1.bytes ?? 0) })]
    }

    // MARK: - Folders

    private var hidden: [URL] { all(in: home).filter { $0.lastPathComponent.hasPrefix(".") } }

    private func children(of folder: URL, hidden: Bool = false) -> [URL] {
        all(in: folder).filter { hidden || !$0.lastPathComponent.hasPrefix(".") }
    }

    private func all(in folder: URL) -> [URL] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return names.sorted().map(folder.appendingPathComponent).filter { Files.isPlain($0) && !isClosed($0.path) }
    }

    private var closed: Set<String> { readsProtected ? [] : Set(Self.protected.map { home.path + "/Library/" + $0 }) }

    private func isClosed(_ path: String) -> Bool {
        !readsProtected && (path.hasSuffix(".photoslibrary") || closed.contains(path))
    }

    private func entry(_ url: URL, name: String? = nil) -> MapEntry {
        var isFolder: ObjCBool = false
        FileManager.default.fileExists(atPath: url.path, isDirectory: &isFolder)
        return MapEntry(kind: isFolder.boolValue ? .folder : .file, name: name ?? url.lastPathComponent, url: url)
    }
}

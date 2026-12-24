import Foundation

/// What a file is, which also says whether it is ticked from the start.
public enum CleanKind: String, CaseIterable, Identifiable, Sendable {
    case leftovers, logs, caches, developer, installers, backups

    public var id: String { rawValue }

    /// Nothing misses these. Caches and builds are made again, which takes time, and an
    /// installer or a backup may be the only one there is.
    public var isSelectedAtFirst: Bool { self == .leftovers || self == .logs }

    /// Every item is worth a look, so none is added up with others.
    public var namesAll: Bool { self == .leftovers || self == .installers || self == .backups }
}

/// Files that belong together, such as everything one app left behind.
public struct CleanItem: Identifiable, Sendable, Equatable {
    public let name: String
    public internal(set) var urls: [URL]
    public internal(set) var bytes: UInt64
    /// Bundle IDs of the apps that use these files.
    public internal(set) var owners: Set<String>
    /// From the user's own folders, not the Library.
    var isUserFile = false

    public var id: String { name }

    init(name: String, urls: [URL], bytes: UInt64, owners: Set<String>) {
        self.name = name
        self.urls = urls
        self.bytes = bytes
        self.owners = owners
    }

    public init(_ file: UserFile) {
        self.init(name: file.name, urls: [file.url], bytes: file.bytes, owners: [])
        isUserFile = true
    }
}

public struct CleanGroup: Identifiable, Sendable, Equatable {
    public let kind: CleanKind
    /// The largest first.
    public internal(set) var items: [CleanItem] = []
    /// Left alone, as their app is open.
    public internal(set) var inUse: [CleanItem] = []

    public var id: CleanKind { kind }
    public var bytes: UInt64 { items.reduce(0) { $0 + $1.bytes } }
}

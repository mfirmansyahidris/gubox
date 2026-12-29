import Foundation

/// What a file is, by why it can go.
public enum CleanKind: String, CaseIterable, Identifiable, Sendable {
    case leftovers, logs, caches, developer, installers, backups

    public var id: String { rawValue }
}

/// A file or folder with the space it takes.
public struct SizedFile: Identifiable, Sendable, Equatable {
    public let url: URL
    public internal(set) var bytes: UInt64 = 0
    public var id: String { url.path }
}

/// What an app uses a file for, by the folder it is in.
public enum FilePart: String, CaseIterable, Sendable {
    case app, data, caches, logs, settings

    public init(_ url: URL, library: URL) {
        let parts = url.pathComponents, above = library.pathComponents
        guard parts.count > above.count, parts.starts(with: above) else { self = .app; return }
        switch parts[above.count] {
        case "Caches": self = .caches
        case "Logs": self = .logs
        case "Preferences", "LaunchAgents": self = .settings
        default: self = .data
        }
    }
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
    /// The space each of the files takes.
    var sizes: [URL: UInt64] = [:]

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
        sizes = [file.url: file.bytes]
    }

    /// The largest first.
    public var files: [SizedFile] {
        urls.map { SizedFile(url: $0, bytes: sizes[$0] ?? 0) }.sorted { ($1.bytes, $0.id) < ($0.bytes, $1.id) }
    }

    /// Only the files with these paths. Nil when it has none of them.
    public func keeping(_ paths: Set<String>) -> CleanItem? {
        var item = self
        item.urls = urls.filter { paths.contains($0.path) }
        item.bytes = item.urls.reduce(0) { $0 + (sizes[$1] ?? 0) }
        return item.urls.isEmpty ? nil : item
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

    /// Only the files with these paths, and none that are left alone.
    public func keeping(_ paths: Set<String>) -> CleanGroup {
        CleanGroup(kind: kind, items: items.compactMap { $0.keeping(paths) })
    }
}

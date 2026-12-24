import Foundation

/// What a file is, which also says whether it is ticked from the start.
public enum CleanKind: String, CaseIterable, Identifiable, Sendable {
    case leftovers, logs, caches, developer

    public var id: String { rawValue }

    /// Nothing misses these. Caches and builds are made again, which takes time.
    public var isSelectedAtFirst: Bool { self == .leftovers || self == .logs }
}

/// Files that belong together, such as everything one app left behind.
public struct CleanItem: Identifiable, Sendable, Equatable {
    public let name: String
    public internal(set) var urls: [URL]
    public internal(set) var bytes: UInt64
    /// Bundle IDs of the apps that use these files.
    public internal(set) var owners: Set<String>

    public var id: String { name }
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

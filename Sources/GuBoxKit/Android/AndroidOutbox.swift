import Foundation

/// What waits on this Mac for the phone's app to be opened. The dashboard adds, the Android
/// helper hands out and removes. Each thing has two files that only the user can read: a copy
/// of what is sent, and its description, which is written last.
public struct AndroidOutbox: Sendable {
    public struct Item: Codable, Equatable, Identifiable, Sendable {
        public var id: UInt64
        public var name: String
        public var size: UInt64
        /// For the phone's clipboard.
        public var isText: Bool
        public var added: Date
    }

    public enum Failure: Error { case folder, empty }

    private let place: URL

    public init(place: URL = .applicationSupportDirectory.appending(path: "guBOX/Outbox")) { self.place = place }

    /// Oldest first.
    public func items() -> [Item] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: place.path)) ?? []
        return names.filter { $0.hasSuffix(".json") }
            .compactMap { try? JSONDecoder().decode(Item.self, from: Data(contentsOf: place.appendingPathComponent($0))) }
            .sorted { ($0.added, $0.id) < ($1.added, $1.id) }
    }

    /// The copy of what is sent.
    public func content(_ item: Item) -> URL { place.appendingPathComponent(Self.name(item.id)) }

    /// Takes no room on the same disk, as APFS shares it until one of the two changes.
    public func add(_ file: URL) throws {
        guard try file.resourceValues(forKeys: [.isDirectoryKey]).isDirectory != true else { throw Failure.folder }
        try add(name: file.lastPathComponent, isText: false) { try FileManager.default.copyItem(at: file.resolvingSymlinksInPath(), to: $0) }
    }

    public func add(text: String) throws {
        guard !text.isEmpty else { throw Failure.empty }
        try add(name: "Text", isText: true) { try Data(text.utf8).write(to: $0) }
    }

    public func remove(_ id: UInt64) {
        let content = place.appendingPathComponent(Self.name(id))
        try? FileManager.default.removeItem(at: content.appendingPathExtension("json"))
        try? FileManager.default.removeItem(at: content)
    }

    public func removeAll() { try? FileManager.default.removeItem(at: place) }

    private func add(name: String, isText: Bool, write: (URL) throws -> Void) throws {
        let files = FileManager.default
        try files.createDirectory(at: place, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        // Small numbers are the list's.
        let id = UInt64.random(in: (1 << 32)...UInt64.max), content = place.appendingPathComponent(Self.name(id))
        do {
            try write(content)
            try files.setAttributes([.posixPermissions: 0o600, .immutable: false], ofItemAtPath: content.path)
            let size = try files.attributesOfItem(atPath: content.path)[.size] as? UInt64 ?? 0
            let item = Item(id: id, name: name, size: size, isText: isText, added: Date())
            try JSONEncoder().encode(item).write(to: content.appendingPathExtension("json"), options: .atomic)
        } catch {
            remove(id)
            throw error
        }
    }

    private static func name(_ id: UInt64) -> String { String(format: "%016llx", id) }
}

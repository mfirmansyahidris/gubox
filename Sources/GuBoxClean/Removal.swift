import Foundation

/// One move to the Trash: a folder there, and where each file in it came from.
public struct Removal: Codable, Identifiable, Sendable, Equatable {
    struct File: Codable, Sendable, Equatable {
        /// Where it was.
        let path: String
        /// Where it is in the folder: the same path, without the home folder.
        let place: String
    }

    public let id: UUID
    public let name: String
    public let date: Date
    public internal(set) var bytes: UInt64
    /// The folder's path. In the Trash, or in guBOX's own folder if a move was cut short.
    var folder: String
    var files: [File]

    /// False once the Trash is emptied.
    var isThere: Bool {
        var info = stat()
        return lstat(folder, &info) == 0 || errno != ENOENT
    }
}

/// The list of removals that can still be put back, in a small file.
struct RemovalLog: Sendable {
    let file: URL
    /// Where a folder is while it moves.
    let work: URL

    func read() -> [Removal] {
        guard let data = try? Data(contentsOf: file) else { return [] }
        return ((try? JSONDecoder().decode([Removal].self, from: data)) ?? []).compactMap(find)
    }

    /// guBOX may have quit just after the folder left the Trash, before it could write that.
    private func find(_ removal: Removal) -> Removal? {
        if removal.isThere { return removal }
        var moved = removal
        moved.folder = work.appendingPathComponent(removal.id.uuidString).appendingPathComponent((removal.folder as NSString).lastPathComponent).path
        return moved.isThere ? moved : nil
    }

    /// Adds it, or changes the one that is there.
    func save(_ removal: Removal) throws {
        try write([removal] + read().filter { $0.id != removal.id })
    }

    func forget(_ id: UUID) {
        try? write(read().filter { $0.id != id })
    }

    private func write(_ removals: [Removal]) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(removals.sorted { $0.date > $1.date }).write(to: file, options: .atomic)
    }
}

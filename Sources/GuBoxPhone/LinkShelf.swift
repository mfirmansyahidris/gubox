import Foundation

/// What the phone may take, read piece by piece as it asks. It asks again for what gets lost,
/// so this Mac only answers. Receiver.java is its other half.
final class LinkShelf {
    struct Thing: Equatable, Sendable {
        var id: UInt64, name: String, size: UInt64, isText: Bool, file: URL
    }

    static let pieceSize = 1100
    /// Pieces for one question.
    static let most = 16

    /// Changes with what is on it. Also the list's own id.
    let revision: UInt32
    let list: Data
    private let things: [UInt64: Thing]
    private var open: [UInt64: Int32] = [:]

    init(_ things: [Thing], revision: UInt32) {
        struct Told: Encodable { var id, name: String, size: UInt64, text: Bool }
        self.revision = revision
        self.things = Dictionary(things.map { ($0.id, $0) }) { first, _ in first }
        list = (try? JSONEncoder().encode(things.map { Told(id: String($0.id, radix: 16), name: $0.name, size: $0.size, text: $0.isText) })) ?? Data("[]".utf8)
    }

    deinit { open.values.forEach { close($0) } }

    /// Nil when it is gone.
    func piece(_ number: UInt32, of id: UInt64) -> Data? {
        let offset = Int(number) * Self.pieceSize
        if id == UInt64(revision) { return offset < list.count ? Data(list.dropFirst(offset).prefix(Self.pieceSize)) : nil }
        guard let thing = things[id] else { return nil }
        let file = open[id] ?? Darwin.open(thing.file.path, O_RDONLY | O_NOFOLLOW)
        guard file >= 0 else { return nil }
        open[id] = file
        var bytes = [UInt8](repeating: 0, count: Self.pieceSize)
        let count = pread(file, &bytes, bytes.count, off_t(offset))
        return count > 0 ? Data(bytes[..<count]) : nil
    }

    func size(of id: UInt64) -> UInt64? { things[id]?.size }
}

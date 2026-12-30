import Foundation

/// Turns the bytes of a session into files. For each file: the size of its description and the
/// description (JSON with "name", and "kind" when it is text for the clipboard
/// or the phone's screen), then parts with their size in front, up to an empty one.
/// A size of 0 in place of a description ends the session.
final class IncomingFiles {
    enum Failure: Error { case noRoom, garbled }

    private(set) var saved: [URL] = []
    /// Never written to a file.
    private(set) var text: String?
    /// Files and texts that are whole.
    private(set) var finished = 0
    private(set) var isDone = false
    /// The phone's screen, piece by piece.
    var screen: (LinkScreen) -> Void = { _ in }

    private let folder: URL
    private var buffer = Data()
    private var name: String?
    private var file: FileHandle?
    private var place: URL?
    private var letters: Data?
    /// What is here of the screen's current piece.
    private var piece: Data?
    /// What is left of the current part.
    private var left = 0
    private static let largestPart = 1 << 20
    /// Android lets apps share less than this.
    private static let largestText = 2 << 20

    init(folder: URL) { self.folder = folder }

    deinit { giveUp() }

    /// What a crash or a power cut left behind. Only while no session is running.
    static func tidy(_ folder: URL) {
        let files = FileManager.default
        for name in (try? files.contentsOfDirectory(atPath: folder.path)) ?? [] where name.hasPrefix(unfinished) && name.count == unfinished.count + 36 {
            try? files.removeItem(at: folder.appendingPathComponent(name))
        }
    }

    private static let unfinished = ".gubox-"

    /// Removes what is unfinished.
    func giveUp() {
        try? file?.close()
        file = nil
        if let place { try? FileManager.default.removeItem(at: place) }
        place = nil
        letters = nil
        if piece != nil {
            piece = nil
            screen(.ended)
        }
    }

    func take(_ data: Data) throws {
        buffer.append(data)
        while !isDone {
            if left > 0 {
                guard !buffer.isEmpty else { return }
                let part = buffer.prefix(left)
                if letters != nil {
                    letters?.append(part)
                    guard letters!.count <= Self.largestText else { throw Failure.garbled }
                }
                do { try file?.write(contentsOf: part) } catch { throw Failure.noRoom }
                piece?.append(part)
                left -= part.count
                drop(part.count)
                if left == 0, let whole = piece {
                    piece = Data()
                    LinkScreen(piece: whole).map(screen)
                }
                continue
            }
            guard buffer.count >= 4 else { return }
            let size = Int(buffer.big(at: 0) as UInt32)
            guard size <= Self.largestPart else { throw Failure.garbled }
            if name != nil {
                drop(4)
                if size == 0 { try finish() } else { left = size }
            } else if size == 0 {
                drop(4)
                isDone = true
            } else {
                guard buffer.count >= 4 + size else { return }
                try start(Data(buffer.dropFirst(4).prefix(size)))
                drop(4 + size)
            }
        }
    }

    /// A new one once it is empty: Data keeps the room of what was removed.
    private func drop(_ count: Int) {
        if count == buffer.count { buffer = Data() } else { buffer.removeFirst(count) }
    }

    private func start(_ description: Data) throws {
        struct Description: Decodable { var name: String, kind: String? }
        guard let told = try? JSONDecoder().decode(Description.self, from: description) else { throw Failure.garbled }
        if told.kind == "text" { return (name, letters) = (told.name, Data()) }
        if told.kind == "screen" {
            (name, piece) = (told.name, Data())
            return screen(.began(String(told.name.prefix(60))))
        }
        let place = folder.appendingPathComponent(Self.unfinished + UUID().uuidString)
        guard FileManager.default.createFile(atPath: place.path, contents: nil), let file = try? FileHandle(forWritingTo: place) else { throw Failure.noRoom }
        (name, self.place, self.file) = (Self.safe(told.name), place, file)
    }

    private func finish() throws {
        if let letters {
            text = String(decoding: letters, as: UTF8.self)
            (name, self.letters) = (nil, nil)
            finished += 1
            return
        }
        if piece != nil {
            (name, piece) = (nil, nil)
            return screen(.ended)
        }
        guard let name, let place else { throw Failure.garbled }
        do { try file?.close() } catch { throw Failure.noRoom }
        file = nil
        // As with AirDrop, macOS checks an app or script from it before it opens.
        var marked = place
        var values = URLResourceValues()
        values.quarantineProperties = [kLSQuarantineAgentNameKey as String: "guBOX", kLSQuarantineTypeKey as String: kLSQuarantineTypeOtherAttachment as String]
        try? marked.setResourceValues(values)
        guard let new = KeptFiles.move(place, to: folder, as: name) else { throw Failure.noRoom }
        saved.append(new)
        finished += 1
        (self.name, self.place) = (nil, nil)
    }

    /// Only a plain, visible name.
    static func safe(_ name: String) -> String {
        let plain = name.map { "/:\0".contains($0) || $0.isNewline ? "-" : $0 }.drop { $0 == "." }
        let short = String(plain).trimmingCharacters(in: .whitespaces)
        guard !short.isEmpty else { return "File" }
        guard short.utf8.count > 200 else { return short }
        let kind = URL(fileURLWithPath: short).pathExtension.prefix(10)
        return String(short.prefix(60)) + (kind.isEmpty ? "" : "." + kind)
    }
}

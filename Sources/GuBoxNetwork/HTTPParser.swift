import Foundation

/// Follows the HTTP/1.1 messages in one direction of a connection, without changing or
/// keeping them: it reports each start line, the size of each body and where it ends.
final class HTTPParser {
    enum Kind { case request, response }

    /// Called with the start line of a message. For responses, returns false when the
    /// message has no body whatever its headers say (an answer to HEAD).
    var onStart: (_ line: String) -> Bool = { _ in true }
    var onBody: (_ bytes: Int) -> Void = { _ in }
    var onEnd: () -> Void = {}

    private enum State { case head, body(Int), chunkSize, chunk(Int), trailer, untilClose, opaque }
    private static let longestHead = 256 * 1024

    private let kind: Kind
    private var state = State.head
    private var line: [UInt8] = []

    init(_ kind: Kind) { self.kind = kind }

    /// The rest of the connection is not HTTP (a WebSocket, for example).
    func stopParsing() { state = .opaque; line = [] }

    func feed(_ data: Data) {
        data.withUnsafeBytes { raw in
            var bytes = raw[...]
            while !bytes.isEmpty { step(&bytes) }
        }
    }

    /// The connection closed: ends a body that had no stated length.
    func close() {
        if case .untilClose = state { state = .head; onEnd() }
    }

    private func step(_ bytes: inout Slice<UnsafeRawBufferPointer>) {
        switch state {
        case .opaque:
            bytes = bytes.suffix(0)
        case .untilClose:
            onBody(bytes.count)
            bytes = bytes.suffix(0)
        case .body(let left):
            let count = min(left, bytes.count)
            onBody(count)
            bytes = bytes.dropFirst(count)
            if count == left { state = .head; onEnd() } else { state = .body(left - count) }
        case .chunk(let left):   // includes the line break after the chunk
            let count = min(left, bytes.count)
            onBody(max(0, min(count, left - 2)))
            bytes = bytes.dropFirst(count)
            state = count == left ? .chunkSize : .chunk(left - count)
        case .chunkSize:
            guard takeLine(&bytes) else { return }
            let digits = line.prefix { $0 != UInt8(ascii: ";") && $0 > 32 }
            let size = Int(String(decoding: digits, as: UTF8.self), radix: 16)
            line.removeAll(keepingCapacity: true)
            guard let size, size >= 0, size < Int.max - 2 else { return stopParsing() }
            state = size == 0 ? .trailer : .chunk(size + 2)
        case .trailer:
            guard takeLine(&bytes) else { return }
            let isLast = line.count <= 2
            line.removeAll(keepingCapacity: true)
            if isLast { state = .head; onEnd() }
        case .head:
            guard takeLine(&bytes) else { return }
            let count = line.count
            guard count <= Self.longestHead else { return stopParsing() }
            if count <= 2 { line.removeAll(keepingCapacity: true); return }   // stray blank line
            if line[count - 2] == 13, count >= 4, line[count - 3] == 10 { finishHead() }
        }
    }

    /// Adds up to the next line feed to `line`; true once it is there.
    private func takeLine(_ bytes: inout Slice<UnsafeRawBufferPointer>) -> Bool {
        guard let end = bytes.firstIndex(of: 10) else {
            line.append(contentsOf: bytes)
            bytes = bytes.suffix(0)
            if line.count > Self.longestHead { stopParsing() }
            return false
        }
        line.append(contentsOf: bytes[bytes.startIndex...end])
        bytes = bytes[(end + 1)...]
        return true
    }

    private func finishHead() {
        let head = line
        line.removeAll(keepingCapacity: true)
        var length: Int?, chunked = false, start = 0, first: ArraySlice<UInt8>?
        while let end = head[start...].firstIndex(of: 10) {
            let text = head[start..<end].last == 13 ? head[start..<(end - 1)] : head[start..<end]
            if first == nil {
                first = text
            } else if let value = Self.value(of: text, named: "content-length") {
                length = Int(value)
            } else if let value = Self.value(of: text, named: "transfer-encoding") {
                chunked = value.contains("chunked")
            }
            start = end + 1
        }
        let startLine = String(decoding: first ?? [], as: UTF8.self)
        guard startLine.contains("HTTP/1.") else { return stopParsing() }
        var hasBody = onStart(startLine)
        if case .opaque = state { return }
        if kind == .response {
            let status = Self.status(startLine)
            if status < 200 { return }   // 100 Continue: the real answer follows
            if status == 204 || status == 304 { hasBody = false }
        }
        if !hasBody {
            onEnd()
        } else if chunked {
            state = .chunkSize
        } else if let length {
            if length > 0 { state = .body(length) } else { onEnd() }
        } else if kind == .response {
            state = .untilClose
        } else {
            onEnd()
        }
    }

    static func status(_ startLine: String) -> Int {
        let parts = startLine.split(separator: " ", maxSplits: 2)
        return parts.count > 1 ? Int(parts[1]) ?? 0 : 0
    }

    private static func value(of line: ArraySlice<UInt8>, named name: StaticString) -> String? {
        let count = name.utf8CodeUnitCount
        guard line.count > count, line[line.startIndex + count] == UInt8(ascii: ":") else { return nil }
        for index in 0..<count where line[line.startIndex + index] | 0x20 != name.utf8Start[index] | 0x20 { return nil }
        return String(decoding: line.dropFirst(count + 1), as: UTF8.self).trimmingCharacters(in: .whitespaces).lowercased()
    }
}

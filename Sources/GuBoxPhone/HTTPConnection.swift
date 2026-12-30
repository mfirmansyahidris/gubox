import Foundation

struct HTTPRequest {
    var method: String
    /// The path only, still percent-encoded.
    var target: String
    /// With lowercase names.
    var headers: [String: String]
}

/// One connection from macOS's own WebDAV client, read and answered on its own thread.
final class HTTPConnection {
    struct Closed: Error {}

    let socket: Int32
    private var incoming = [UInt8](repeating: 0, count: 256 << 10)
    private var buffer = Data()

    init(_ socket: Int32) { self.socket = socket }

    /// Nil when the other side is done.
    func request() throws -> HTTPRequest? {
        let end = Data("\r\n\r\n".utf8)
        while true {
            if let found = buffer.range(of: end) {
                let head = String(decoding: buffer[..<found.lowerBound], as: UTF8.self)
                buffer.removeSubrange(..<found.upperBound)
                return Self.parse(head)
            }
            guard buffer.count < 64 << 10 else { throw Closed() }
            guard try fill() else { return nil }
        }
    }

    static func parse(_ head: String) -> HTTPRequest? {
        let lines = head.components(separatedBy: "\r\n")
        let first = lines[0].split(separator: " ")
        guard first.count == 3, first[2].hasPrefix("HTTP/1.") else { return nil }
        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { continue }
            headers[line[..<colon].lowercased()] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }
        return HTTPRequest(method: String(first[0]), target: path(String(first[1])), headers: headers)
    }

    /// The path of a target or a whole address, without the query.
    static func path(_ target: String) -> String {
        var rest = target[...]
        if let scheme = rest.range(of: "://") { rest = rest[scheme.upperBound...].drop { $0 != "/" } }
        return String(rest.prefix { $0 != "?" && $0 != "#" })
    }

    /// Hands over the request's body in parts.
    func body(of request: HTTPRequest, _ take: (Data) throws -> Void) throws {
        if request.headers["expect"]?.lowercased() == "100-continue" { try send(Data("HTTP/1.1 100 Continue\r\n\r\n".utf8)) }
        if request.headers["transfer-encoding"]?.lowercased() == "chunked" {
            while true {
                let line = try line().prefix { $0 != ";" }.trimmingCharacters(in: .whitespaces)
                guard let size = Int(line, radix: 16), size >= 0 else { throw Closed() }
                if size == 0 { break }
                try bytes(size, take)
                _ = try self.line()
            }
            while try !line().isEmpty {}
        } else if let size = request.headers["content-length"].flatMap(Int.init), size > 0 {
            try bytes(size, take)
        }
    }

    private func bytes(_ count: Int, _ take: (Data) throws -> Void) throws {
        var left = count
        while left > 0 {
            if buffer.isEmpty { guard try fill() else { throw Closed() } }
            let part = Data(buffer.prefix(left))
            // A new one once it is empty: Data keeps the room of what was removed.
            if part.count == buffer.count { buffer = Data() } else { buffer.removeFirst(part.count) }
            left -= part.count
            try take(part)
        }
    }

    private func line() throws -> String {
        let end = Data("\r\n".utf8)
        while true {
            if let found = buffer.range(of: end) {
                let line = String(decoding: buffer[..<found.lowerBound], as: UTF8.self)
                buffer.removeSubrange(..<found.upperBound)
                return line
            }
            guard buffer.count < 64 << 10, try fill() else { throw Closed() }
        }
    }

    private func fill() throws -> Bool {
        let count = recv(socket, &incoming, incoming.count, 0)
        guard count >= 0 else { throw Closed() }
        buffer.append(contentsOf: incoming[..<count])
        return count > 0
    }

    func send(_ data: Data) throws {
        try data.withUnsafeBytes { bytes in
            var sent = 0
            while sent < bytes.count {
                let count = Darwin.send(socket, bytes.baseAddress! + sent, bytes.count - sent, 0)
                guard count > 0 else { throw Closed() }
                sent += count
            }
        }
    }

    /// `length` when the body follows by itself.
    func reply(_ code: Int, _ headers: [String: String] = [:], body: Data = Data(), length: UInt64? = nil) throws {
        var head = "HTTP/1.1 \(code) \(code < 300 ? "OK" : "Error")\r\n"
        for (name, value) in headers { head += "\(name): \(value)\r\n" }
        if code != 204 { head += "Content-Length: \(length ?? UInt64(body.count))\r\n" }
        try send(Data((head + "\r\n").utf8) + body)
    }
}

import Foundation
import GuBoxKit

/// Serves `DriveFiles` over WebDAV, to this Mac only and with a password, so that macOS can show
/// them as a drive without an extension. Runs only while the phone is in Finder.
public final class DriveServer {
    public let name: String
    public let password = UUID().uuidString
    public private(set) var port: UInt16 = 0
    static let user = "gubox"

    /// A file broke off halfway. The drive has to go then; see `breakOff`.
    var onBroken: (() -> Void)?

    /// A file didn't reach the phone: its name, why, and the folder that has it now, if any.
    var onUnsent: ((String, AndroidUnsent.Reason, String?) -> Void)?
    var keptFiles = KeptFiles()

    private let files: DriveFiles
    private var listener: Int32 = -1
    private let lock = NSLock()
    private var sockets: Set<Int32> = []
    /// The ones a file is coming in on. They stay open until that is dealt with.
    private var uploads: Set<Int32> = []
    private var isStopped = false
    /// What Finder keeps next to files (._name, .DS_Store). Only useful to a Mac, so it stays here.
    private var asides: [[String]: (data: Data, date: Date)] = [:]
    private static let asidesLimit = 32 << 20
    private static let readSize = 2 << 20
    private let started = Date()

    public init(_ files: DriveFiles, name: String) {
        self.files = files
        let clean = name.map { "/:%?#\\".contains($0) || $0.isNewline ? "-" : $0 }
        self.name = clean.isEmpty || clean.first == "." ? "Android" : String(clean)
    }

    public var url: URL {
        URL(string: "http://127.0.0.1:\(port)/")!.appendingPathComponent(name, isDirectory: true)
    }

    // MARK: - Connections

    public func start() throws {
        let listener = socket(AF_INET, SOCK_STREAM, 0)
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        var size = socklen_t(MemoryLayout<sockaddr_in>.size)
        let isListening = withUnsafeMutablePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(listener, $0, size) == 0 && listen(listener, 16) == 0 && getsockname(listener, $0, &size) == 0
            }
        }
        guard isListening else {
            Darwin.close(listener)
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        port = UInt16(bigEndian: address.sin_port)
        self.listener = listener
        Thread.detachNewThread { [weak self] in
            while true {
                let socket = accept(listener, nil, nil)
                guard socket >= 0 else { if errno == EINTR || errno == ECONNABORTED { continue } else { return } }
                guard let self, self.keep(socket) else { Darwin.close(socket); return }
                Thread.detachNewThread { [weak self] in self?.serve(socket) }
            }
        }
    }

    public func stop() {
        lock.lock()
        defer { lock.unlock() }
        guard !isStopped else { return }
        isStopped = true
        shutdown(listener, SHUT_RDWR)
        Darwin.close(listener)
        sockets.subtracting(uploads).forEach { shutdown($0, SHUT_RDWR) }
    }

    private func keep(_ socket: Int32) -> Bool {
        var on: Int32 = 1
        setsockopt(socket, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
        setsockopt(socket, IPPROTO_TCP, TCP_NODELAY, &on, socklen_t(MemoryLayout<Int32>.size))
        lock.lock()
        defer { lock.unlock() }
        if !isStopped { sockets.insert(socket) }
        return !isStopped
    }

    private func serve(_ socket: Int32) {
        let connection = HTTPConnection(socket)
        while let request = try? connection.request() {
            let goesOn = autoreleasepool { (try? answer(request, on: connection)) ?? false }
            if !goesOn { break }
        }
        lock.lock()
        sockets.remove(socket)
        Darwin.close(socket)
        lock.unlock()
    }

    // MARK: - Requests

    /// False to end the connection.
    private func answer(_ request: HTTPRequest, on connection: HTTPConnection) throws -> Bool {
        let expected = "Basic " + Data("\(Self.user):\(password)".utf8).base64EncodedString()
        guard request.headers["authorization"] == expected else {
            try connection.body(of: request) { _ in }
            try connection.reply(401, ["WWW-Authenticate": "Basic realm=\"guBOX\""])
            return true
        }
        guard let path = path(request.target) else {
            try connection.body(of: request) { _ in }
            try connection.reply(404)
            return true
        }
        if request.method == "PUT" { return try put(path, request, on: connection) }
        try connection.body(of: request) { _ in }
        do {
            switch request.method {
            case "OPTIONS":
                try connection.reply(200, ["DAV": "1, 2", "Allow": "OPTIONS, GET, HEAD, PUT, DELETE, MKCOL, MOVE, PROPFIND, LOCK, UNLOCK"])
            case "PROPFIND": try list(path, isDeep: request.headers["depth"] != "0", on: connection)
            case "GET", "HEAD": return try get(path, request, on: connection)
            case "MKCOL":
                guard !Self.isAside(path), !Self.isUnwanted(path) else { try connection.reply(403); break }
                try files.makeFolder(path)
                try connection.reply(201)
            case "DELETE":
                if dropAside(path) == nil { try files.delete(path) }
                forgetAsides(under: path)
                try connection.reply(204)
            case "MOVE": try move(path, request, on: connection)
            case "LOCK": try lockAnswer(path, on: connection)
            case "UNLOCK": try connection.reply(204)
            default: try connection.reply(501)
            }
        } catch let error as PhoneError {
            try connection.reply(Self.status(error))
        }
        return true
    }

    private static func status(_ error: PhoneError) -> Int {
        switch error {
        case .notFound: 404
        case .exists: 412
        case .full: 507
        case .refused, .notSupported: 403
        case .lost, .inUse: 503
        }
    }

    /// The names below the drive, or nil for an address outside it.
    private func path(_ target: String) -> [String]? {
        var names: [String] = []
        for part in target.split(separator: "/") {
            guard let name = String(part).removingPercentEncoding, name != "..", !name.contains("/") else { return nil }
            if name != "." { names.append(name.precomposedStringWithCanonicalMapping) }
        }
        guard names.first == name.precomposedStringWithCanonicalMapping else { return nil }
        return Array(names.dropFirst())
    }

    private func href(_ path: [String], isFolder: Bool) -> String {
        let allowed = CharacterSet.urlPathAllowed.subtracting(CharacterSet(charactersIn: "/&;:"))
        let names = ([name] + path).map { $0.addingPercentEncoding(withAllowedCharacters: allowed) ?? "" }
        return "/" + names.joined(separator: "/") + (isFolder ? "/" : "")
    }

    private func list(_ path: [String], isDeep: Bool, on connection: HTTPConnection) throws {
        let item = Self.isAside(path) ? aside(path) : try files.item(at: path)
        guard let item else { return try connection.reply(404) }
        var xml = "<?xml version=\"1.0\" encoding=\"utf-8\"?>\n<D:multistatus xmlns:D=\"DAV:\">"
        xml += entry(path, item)
        if isDeep, item.isFolder {
            for child in try files.children(of: path) { xml += entry(path + [child.name], child) }
        }
        try connection.reply(207, ["Content-Type": "text/xml; charset=\"utf-8\""], body: Data((xml + "</D:multistatus>").utf8))
    }

    /// Without the free space (`quota-available-bytes`): asked for it while mounting, macOS's
    /// client waits for itself for a minute.
    private func entry(_ path: [String], _ item: DriveItem) -> String {
        var properties = item.isFolder ? "<D:resourcetype><D:collection/></D:resourcetype>"
            : "<D:resourcetype/><D:getcontentlength>\(item.size)</D:getcontentlength>"
        properties += "<D:getlastmodified>\(Self.http(item.modified ?? started))</D:getlastmodified>"
        return "<D:response><D:href>\(href(path, isFolder: item.isFolder))</D:href><D:propstat><D:prop>\(properties)</D:prop>"
            + "<D:status>HTTP/1.1 200 OK</D:status></D:propstat></D:response>"
    }

    private func get(_ path: [String], _ request: HTTPRequest, on connection: HTTPConnection) throws -> Bool {
        let kept = Self.isAside(path) ? asideData(path) : nil
        let item = Self.isAside(path) ? aside(path) : try files.item(at: path)
        guard let item, !item.isFolder else { try connection.reply(404); return true }
        var headers = ["Accept-Ranges": "bytes", "Last-Modified": Self.http(item.modified ?? started)]
        var range = 0..<item.size, code = 200
        if let wanted = request.headers["range"] {
            guard let found = Self.range(wanted, of: item.size) else {
                try connection.reply(416, ["Content-Range": "bytes */\(item.size)"])
                return true
            }
            range = found
            code = 206
            headers["Content-Range"] = "bytes \(range.lowerBound)-\(range.upperBound - 1)/\(item.size)"
        }
        let length = range.upperBound - range.lowerBound
        if request.method == "HEAD" || length == 0 {
            try connection.reply(code, headers, length: length)
            return true
        }
        func part(_ offset: UInt64) throws -> Data {
            let count = Int(min(UInt64(Self.readSize), range.upperBound - offset))
            if let kept { return Data(kept.dropFirst(Int(offset)).prefix(count)) }
            return try files.read(path, from: offset, count: count)
        }
        // Before the first part there is still time to say that it failed.
        var data: Data, offset = range.lowerBound
        do { data = try part(offset) } catch PhoneError.lost { return breakOff() }
        try connection.reply(code, headers, length: length)
        do {
            while true {
                guard !data.isEmpty else { return breakOff() }
                try connection.send(data)
                offset += UInt64(data.count)
                guard offset < range.upperBound else { return true }
                data = Data()
                try autoreleasepool { data = try part(offset) }
            }
        } catch is PhoneError {
            return breakOff()
        }
    }

    /// macOS takes a download that ends early for the whole file, and a copy of it would seem fine.
    /// So this keeps it waiting until the drive is being removed, which makes the copy fail.
    private func breakOff() -> Bool {
        onBroken?()
        for _ in 0..<600 {
            lock.lock()
            let isOver = isStopped
            lock.unlock()
            if isOver { break }
            usleep(100_000)
        }
        return false
    }

    /// "bytes=0-99", "bytes=100-" or "bytes=-100". Only the first range counts.
    static func range(_ text: String, of size: UInt64) -> Range<UInt64>? {
        guard text.hasPrefix("bytes="), size > 0 else { return nil }
        let first = text.dropFirst(6).prefix { $0 != "," }
        let ends = first.split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
        guard ends.count == 2 else { return nil }
        if ends[0].isEmpty { return UInt64(ends[1]).flatMap { $0 > 0 ? (size - min($0, size))..<size : nil } }
        guard let start = UInt64(ends[0]), start < size else { return nil }
        guard let end = ends[1].isEmpty ? size - 1 : UInt64(ends[1]), end >= start else { return nil }
        return start..<(min(end, size - 1) + 1)
    }

    /// The whole file comes to this Mac first: the phone must know its size before it starts.
    private func put(_ path: [String], _ request: HTTPRequest, on connection: HTTPConnection) throws -> Bool {
        if Self.isAside(path) {
            var data = Data()
            try connection.body(of: request) { if data.count <= Self.asidesLimit { data.append($0) } }
            keepAside(path, data)
            try connection.reply(201)
            return true
        }
        // Never cut short: macOS reports no failed copy (`AndroidUnsent`), so this must have all of it.
        startUpload(connection.socket)
        let place = FileManager.default.temporaryDirectory.appendingPathComponent("gubox-\(UUID().uuidString)")
        FileManager.default.createFile(atPath: place.path, contents: nil, attributes: [.posixPermissions: 0o600])
        let file = try? FileHandle(forUpdating: place)
        defer {
            try? file?.close()
            try? FileManager.default.removeItem(at: place)
        }
        var size: UInt64 = 0, isWhole = file != nil
        do {
            try connection.body(of: request) { part in
                size += UInt64(part.count)
                autoreleasepool { if isWhole { do { try file?.write(contentsOf: part) } catch { isWhole = false } } }
            }
        } catch {
            _ = endUpload(connection.socket)
            throw error
        }
        var failure: PhoneError?
        do {
            guard let file, isWhole else { throw PhoneError.full }
            try file.seek(toOffset: 0)
            try files.write(file, size: size, to: path)
        } catch {
            failure = error as? PhoneError ?? .notSupported
        }
        if let failure, size > 0 {
            let folder = isWhole ? keptFiles.keep(place, as: path.last ?? name) : nil
            onUnsent?(path.last ?? name, failure == .full ? .full : failure == .lost ? .disconnected : .refused, folder?.path)
            // The empty file that Finder starts a copy with would look like the real one.
            if failure != .lost, let left = try? files.item(at: path), !left.isFolder, left.size == 0 { try? files.delete(path) }
        }
        let goesOn = endUpload(connection.socket)
        try connection.reply(failure.map(Self.status) ?? 201)
        return goesOn
    }

    private func startUpload(_ socket: Int32) {
        lock.lock()
        defer { lock.unlock() }
        uploads.insert(socket)
    }

    /// False when the server stopped meanwhile.
    private func endUpload(_ socket: Int32) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        uploads.remove(socket)
        return !isStopped
    }

    /// After `stop`: until each file that was on its way is on the phone or kept on this Mac.
    func waitForUploads() {
        for _ in 0..<300 {
            lock.lock()
            let isDone = uploads.isEmpty
            lock.unlock()
            if isDone { return }
            usleep(100_000)
        }
    }

    private func move(_ path: [String], _ request: HTTPRequest, on connection: HTTPConnection) throws {
        guard let new = request.headers["destination"].flatMap({ self.path(HTTPConnection.path($0)) }), !new.isEmpty, !path.isEmpty else {
            return try connection.reply(403)
        }
        if let kept = dropAside(path) {
            // A plain name now: that file should be on the phone, which Finder makes itself.
            guard Self.isAside(new) else { return try connection.reply(403) }
            keepAside(new, kept)
            return try connection.reply(201)
        }
        guard !Self.isAside(new) else { return try connection.reply(403) }
        if path != new, try files.item(at: new) != nil {
            guard request.headers["overwrite"]?.uppercased() != "F" else { throw PhoneError.exists }
            // The one that is there goes only once the other has its place.
            let old = new.dropLast() + [".gubox-\(UUID().uuidString)"]
            try files.move(new, to: Array(old))
            do {
                try files.move(path, to: new)
            } catch {
                try? files.move(Array(old), to: new)
                throw error
            }
            try files.delete(Array(old))
        } else {
            try files.move(path, to: new)
        }
        forgetAsides(under: path)
        try connection.reply(201)
    }

    /// Only one Mac uses this, so every lock is given. macOS doesn't write without one.
    private func lockAnswer(_ path: [String], on connection: HTTPConnection) throws {
        let token = "opaquelocktoken:\(UUID().uuidString)"
        let xml = "<?xml version=\"1.0\" encoding=\"utf-8\"?>\n<D:prop xmlns:D=\"DAV:\"><D:lockdiscovery><D:activelock>"
            + "<D:locktype><D:write/></D:locktype><D:lockscope><D:exclusive/></D:lockscope><D:depth>0</D:depth>"
            + "<D:timeout>Second-600</D:timeout><D:locktoken><D:href>\(token)</D:href></D:locktoken>"
            + "</D:activelock></D:lockdiscovery></D:prop>"
        try connection.reply(200, ["Lock-Token": "<\(token)>", "Content-Type": "text/xml; charset=\"utf-8\""], body: Data(xml.utf8))
    }

    /// Not a DateFormatter: a folder can have thousands of files.
    private static func http(_ date: Date) -> String {
        var seconds = time_t(date.timeIntervalSince1970), parts = tm()
        gmtime_r(&seconds, &parts)
        let days = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
        let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
        return String(format: "%@, %02d %@ %d %02d:%02d:%02d GMT", days[Int(parts.tm_wday)], parts.tm_mday, months[Int(parts.tm_mon)],
                      parts.tm_year + 1900, parts.tm_hour, parts.tm_min, parts.tm_sec)
    }

    // MARK: - What only a Mac needs

    static func isAside(_ path: [String]) -> Bool {
        path.last.map { $0.hasPrefix("._") || $0 == ".DS_Store" } ?? false
    }

    /// Folders macOS makes on any drive for itself.
    private static func isUnwanted(_ path: [String]) -> Bool {
        path.last.map { [".TemporaryItems", ".Trashes", ".Spotlight-V100", ".fseventsd"].contains($0) } ?? false
    }

    private func aside(_ path: [String]) -> DriveItem? {
        lock.lock()
        defer { lock.unlock() }
        return asides[path].map { DriveItem(name: path.last ?? "", isFolder: false, size: UInt64($0.data.count), modified: $0.date) }
    }

    private func asideData(_ path: [String]) -> Data? {
        lock.lock()
        defer { lock.unlock() }
        return asides[path]?.data
    }

    private func keepAside(_ path: [String], _ data: Data) {
        lock.lock()
        defer { lock.unlock() }
        asides[path] = (data, Date())
        var size = asides.values.reduce(0) { $0 + $1.data.count }
        while size > Self.asidesLimit, let oldest = asides.min(by: { $0.value.date < $1.value.date }) {
            asides[oldest.key] = nil
            size -= oldest.value.data.count
        }
    }

    private func dropAside(_ path: [String]) -> Data? {
        lock.lock()
        defer { lock.unlock() }
        return asides.removeValue(forKey: path)?.data
    }

    private func forgetAsides(under path: [String]) {
        lock.lock()
        defer { lock.unlock() }
        asides = asides.filter { !$0.key.starts(with: path) }
    }
}

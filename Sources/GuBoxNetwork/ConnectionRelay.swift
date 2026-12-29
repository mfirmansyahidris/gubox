import Darwin
import Foundation

private typealias Event = kevent

/// Receives the connections the firewall redirects and passes them on, still encrypted,
/// to where they were going. Notes who opened each one, its domain, size and duration.
///
/// One thread serves every connection and sleeps while nothing happens.
public final class ConnectionRelay {
    /// The relay's own connections leave from these ports, which the firewall lets through.
    static let ownPorts: ClosedRange<UInt16> = 20_000...35_999
    static let target: UInt16 = 443

    public private(set) var port: UInt16 = 0

    /// Called on the relay's thread every few seconds: a sign that it still works.
    var onBeat: (() -> Void)?

    private final class Direction {
        let from: Int32, to: Int32
        var waiting: [UInt8] = []
        var isReading = false, isWriting = false
        /// Nothing more will be read; then that this was also passed on.
        var ended = false, closed = false
        var bytes = 0
        init(from: Int32, to: Int32) { (self.from, self.to) = (from, to) }
    }

    private final class Link {
        let up: Direction, down: Direction
        let pid: pid_t, address: String
        let start = Date()
        var hello = TLSHello()
        var entry: Entry?
        var isConnected = false
        init(client: Int32, server: Int32, pid: pid_t, address: String) {
            up = Direction(from: client, to: server)
            down = Direction(from: server, to: client)
            (self.pid, self.address) = (pid, address)
        }
    }

    private let changes = Changes()
    private var listener: Int32 = -1
    private var events: Int32 = -1
    private var links: [Int32: Link] = [:]
    /// Closed after the current round, so a number can't be reused within it.
    private var toClose: [Int32] = []
    private var nextPort = UInt16.random(in: ConnectionRelay.ownPorts)
    private var nextID = 0
    private var knownHosts = Set<String>()
    private let buffer = UnsafeMutableRawBufferPointer.allocate(byteCount: 65_536, alignment: 16)
    private let ended = DispatchSemaphore(value: 0)
    private var isRunning = false
    /// Tests only: programs connect to the relay itself, and it passes them on to here.
    private let testTarget: (() -> sockaddr_in?)?

    public convenience init() { self.init(testTarget: nil) }
    init(testTarget: (() -> sockaddr_in?)?) { self.testTarget = testTarget }

    deinit { buffer.deallocate() }

    public func takeChanges() -> [Entry] { changes.take() }

    // MARK: - Starting and stopping

    public func start() throws {
        // Two files per connection; apps start with room for only 256.
        var limit = rlimit()
        if getrlimit(RLIMIT_NOFILE, &limit) == 0, limit.rlim_cur < 20_000 {
            limit.rlim_cur = min(limit.rlim_max, 20_000)
            setrlimit(RLIMIT_NOFILE, &limit)
        }
        listener = socket(AF_INET, SOCK_STREAM, 0)
        var address = Self.address(UInt32(INADDR_LOOPBACK).bigEndian, 0)
        events = kqueue()
        guard listener >= 0, events >= 0, Self.with(&address, { bind(listener, $0, $1) }) == 0, listen(listener, 1_024) == 0 else {
            let code = POSIXErrorCode(rawValue: errno) ?? .EIO
            closeAll()
            throw POSIXError(code)
        }
        Self.prepare(listener)
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        withUnsafeMutablePointer(to: &address) { pointer in
            _ = pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(listener, $0, &length) }
        }
        port = address.sin_port.byteSwapped
        watch(listener, EVFILT_READ, true)
        var stop = Event(ident: 0, filter: Int16(EVFILT_USER), flags: UInt16(EV_ADD | EV_CLEAR), fflags: 0, data: 0, udata: nil)
        kevent(events, &stop, 1, nil, 0, nil)
        isRunning = true
        let thread = Thread { [self] in run() }
        thread.qualityOfService = .userInitiated
        thread.name = "relay"
        thread.start()
    }

    /// Closes every connection through the relay.
    public func stop() {
        guard isRunning else { return }
        isRunning = false
        var stop = Event(ident: 0, filter: Int16(EVFILT_USER), flags: 0, fflags: UInt32(NOTE_TRIGGER), data: 0, udata: nil)
        kevent(events, &stop, 1, nil, 0, nil)
        ended.wait()
    }

    private func closeAll() {
        for descriptor in [listener, events] where descriptor >= 0 { Darwin.close(descriptor) }
        (listener, events) = (-1, -1)
    }

    // MARK: - The thread

    private func run() {
        var ready = [Event](repeating: Event(), count: 256)
        var beat = Date.distantPast
        loop: while true {
            if -beat.timeIntervalSinceNow >= 2.9 {
                onBeat?()
                beat = Date()
            }
            var pause = timespec(tv_sec: 3, tv_nsec: 0)
            let count = kevent(events, nil, 0, &ready, Int32(ready.count), &pause)
            if count < 0, errno != EINTR { break }
            for event in ready.prefix(Int(max(0, count))) {
                if event.filter == EVFILT_USER { break loop }
                let descriptor = Int32(event.ident)
                if descriptor == listener { accept(); continue }
                guard let link = links[descriptor] else { continue }
                if event.filter == EVFILT_READ { read(link, descriptor) } else { write(link, descriptor) }
            }
            toClose.forEach { Darwin.close($0) }
            toClose = []
        }
        for link in Array(links.values) { close(link) }   // each is listed twice; the second time does nothing
        toClose.forEach { Darwin.close($0) }
        toClose = []
        closeAll()
        ended.signal()
    }

    private func accept() {
        // One look at the system's list serves every connection that is waiting.
        var table: ConnectionTable?
        while true {
            var from = sockaddr_in()
            var length = socklen_t(MemoryLayout<sockaddr_in>.size)
            let client = withUnsafeMutablePointer(to: &from) { pointer in
                pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.accept(listener, $0, &length) }
            }
            guard client >= 0 else { return }
            Self.prepare(client)
            let peer = ConnectionTable.Peer(address: from.sin_addr.s_addr, port: from.sin_port.byteSwapped)
            if table?[peer] == nil { table = .current(to: testTarget == nil ? Self.target : port) }
            // Not redirected, or already gone: there is nowhere to pass it on to.
            guard let owner = table?[peer], let target = testTarget.map({ $0() }) ?? Self.address(owner.address, owner.port) else {
                Darwin.close(client)
                continue
            }
            let pid = owner.pid
            let text = String(cString: inet_ntoa(target.sin_addr))
            guard let server = connect(to: target) else {
                let link = Link(client: client, server: -1, pid: pid, address: text)
                finish(link, failure: "Can't connect")
                Darwin.close(client)
                continue
            }
            let link = Link(client: client, server: server, pid: pid, address: text)
            links[client] = link
            links[server] = link
            // The greeting is read at once, so the line shows its domain also if the server never answers.
            setReading(link.up, true)
            setWriting(link.up, true)
        }
    }

    private func connect(to target: sockaddr_in) -> Int32? {
        for _ in 0..<64 {
            let server = socket(AF_INET, SOCK_STREAM, 0)
            guard server >= 0 else { return nil }
            Self.prepare(server)
            var on: Int32 = 1
            setsockopt(server, SOL_SOCKET, SO_REUSEADDR, &on, socklen_t(MemoryLayout<Int32>.size))
            var own = Self.address(INADDR_ANY.bigEndian, nextPort), target = target
            nextPort = nextPort == Self.ownPorts.upperBound ? Self.ownPorts.lowerBound : nextPort + 1
            if Self.with(&own, { bind(server, $0, $1) }) == 0 {
                if Self.with(&target, { Darwin.connect(server, $0, $1) }) == 0 || errno == EINPROGRESS { return server }
            }
            let isTaken = errno == EADDRINUSE || errno == EADDRNOTAVAIL
            Darwin.close(server)
            if !isTaken { return nil }
        }
        return nil
    }

    // MARK: - Moving bytes

    private func read(_ link: Link, _ descriptor: Int32) {
        let isUp = descriptor == link.up.from
        let count = Darwin.read(descriptor, buffer.baseAddress, buffer.count)
        if count < 0 {
            if errno != EAGAIN, errno != EINTR { close(link) }
            return
        }
        let data = UnsafeRawBufferPointer(rebasing: buffer[..<count])
        if isUp, !link.hello.isDone {
            link.hello.feed(data)
            if link.hello.isDone || count == 0 { begin(link) }
        } else if !isUp, link.entry == nil {
            begin(link)
        }
        if isUp { pass(link, link.up, data) } else { pass(link, link.down, data) }
    }

    private func pass(_ link: Link, _ way: Direction, _ data: UnsafeRawBufferPointer) {
        way.bytes += data.count
        if data.isEmpty {
            way.ended = true
            setReading(way, false)
            return settle(link, way)
        }
        var sent = 0
        if way.waiting.isEmpty, link.isConnected {
            sent = Darwin.write(way.to, data.baseAddress, data.count)
            if sent < 0 {
                guard errno == EAGAIN || errno == EINTR else { return close(link) }
                sent = 0
            }
        }
        if sent < data.count {
            // The reader is slower: keep the rest and read no more until it is sent.
            way.waiting += data[sent...]
            setReading(way, false)
            setWriting(way, true)
        }
    }

    private func write(_ link: Link, _ descriptor: Int32) {
        if descriptor == link.up.to, !link.isConnected {
            var code: Int32 = 0, length = socklen_t(MemoryLayout<Int32>.size)
            getsockopt(descriptor, SOL_SOCKET, SO_ERROR, &code, &length)
            if code != 0 {
                return close(link, failure: code == ECONNREFUSED ? "Connection refused" : code == ETIMEDOUT ? "Timed out" : "Can't connect")
            }
            link.isConnected = true
            setReading(link.down, true)
        }
        if descriptor == link.up.to { flush(link, link.up) } else { flush(link, link.down) }
    }

    private func flush(_ link: Link, _ way: Direction) {
        if !way.waiting.isEmpty {
            let sent = Darwin.write(way.to, way.waiting, way.waiting.count)
            if sent < 0 {
                if errno != EAGAIN, errno != EINTR { close(link) }
                return
            }
            if sent < way.waiting.count {
                way.waiting.removeFirst(sent)
                return
            }
            way.waiting = []
        }
        setWriting(way, false)
        if !way.ended { setReading(way, true) }
        settle(link, way)
    }

    /// Passes on that one side finished, and closes both once both have.
    private func settle(_ link: Link, _ way: Direction) {
        guard way.ended, !way.closed, way.waiting.isEmpty, link.isConnected else { return }
        way.closed = true
        shutdown(way.to, SHUT_WR)
        if link.up.closed, link.down.closed { close(link) }
    }

    private func close(_ link: Link, failure: String? = nil) {
        guard links[link.up.from] === link else { return }
        for descriptor in [link.up.from, link.up.to] {
            links[descriptor] = nil
            toClose.append(descriptor)
        }
        finish(link, failure: failure)
    }

    private func setReading(_ way: Direction, _ on: Bool) {
        guard way.isReading != on else { return }
        way.isReading = on
        watch(way.from, EVFILT_READ, on)
    }

    private func setWriting(_ way: Direction, _ on: Bool) {
        guard way.isWriting != on else { return }
        way.isWriting = on
        watch(way.to, EVFILT_WRITE, on)
    }

    private func watch(_ descriptor: Int32, _ filter: Int32, _ on: Bool) {
        var change = Event(ident: UInt(descriptor), filter: Int16(filter), flags: UInt16(on ? EV_ADD : EV_DELETE), fflags: 0, data: 0, udata: nil)
        kevent(events, &change, 1, nil, 0, nil)
    }

    // MARK: - Lines

    private func begin(_ link: Link) {
        guard link.entry == nil else { return }
        let host = link.hello.domain ?? link.address
        let entry = Entry(
            id: nextID, start: link.start, process: ProcessFinder.name(of: link.pid), method: nil, host: host, path: "", port: Int(Self.target),
            address: link.address, status: nil, duration: nil, size: 0, failure: nil, isNewHost: knownHosts.insert(host).inserted)
        nextID += 1
        link.entry = entry
        changes.note(entry)
    }

    private func finish(_ link: Link, failure: String?) {
        begin(link)
        guard var entry = link.entry else { return }
        entry.duration = Date().timeIntervalSince(entry.start)
        entry.size = link.down.bytes
        entry.failure = failure
        changes.note(entry)
    }

    // MARK: - Helpers

    private static func prepare(_ descriptor: Int32) {
        var on: Int32 = 1
        let size = socklen_t(MemoryLayout<Int32>.size)
        setsockopt(descriptor, SOL_SOCKET, SO_NOSIGPIPE, &on, size)
        setsockopt(descriptor, IPPROTO_TCP, TCP_NODELAY, &on, size)
        _ = fcntl(descriptor, F_SETFL, fcntl(descriptor, F_GETFL) | O_NONBLOCK)
        _ = fcntl(descriptor, F_SETFD, FD_CLOEXEC)
    }

    static func address(_ address: UInt32, _ port: UInt16) -> sockaddr_in {
        var result = sockaddr_in()
        result.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        result.sin_family = sa_family_t(AF_INET)
        result.sin_addr.s_addr = address
        result.sin_port = port.byteSwapped
        return result
    }

    static func with<T>(_ address: inout sockaddr_in, _ use: (UnsafePointer<sockaddr>, socklen_t) -> T) -> T {
        withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { use($0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
    }
}

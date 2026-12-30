import CryptoKit
import Foundation

/// Takes files and the screen from the phone's app, and gives it what is on the shelf, over UDP, on the same network or straight through the
/// internet. One thread, which sleeps until a packet comes.
public final class LinkReceiver: @unchecked Sendable {
    public struct Events {
        /// The phone's name, each time it says hello.
        public var phone: (String) -> Void = { _ in }
        /// A session's files, once they are all in the folder.
        public var files: ([URL]) -> Void = { _ in }
        /// Text for the clipboard.
        public var text: (String) -> Void = { _ in }
        /// The phone's screen, with the session it comes in.
        public var screen: (Data, LinkScreen) -> Void = { _, _ in }
        /// How much of a thing from the shelf the phone asked for, in percent.
        public var giving: (UInt64, Int) -> Void = { _, _ in }
        /// The phone has it.
        public var given: (UInt64) -> Void = { _ in }
        public init() {}
    }

    /// What the phone is told with each ack.
    enum State: UInt8 { case fine = 0, noRoom = 1, garbled = 2, closed = 3, off = 4 }

    static let windowSize = 1024
    static let windowBytes = windowSize / 8

    private final class Session {
        let id: Data, macPart = LinkKeys.random(16), greeting: SymmetricKey, key: SymmetricKey, files: IncomingFiles
        var peer: sockaddr_in
        var next: UInt32 = 0, waiting: [UInt32: Data] = [:]
        var echo: UInt32 = 0, acks: UInt64 = 0, pieces: UInt64 = 0, unacked = 0
        var state = State.fine, isTold = false, hasData = false
        var heard = Date()

        init(_ id: Data, pair: Data, peer: sockaddr_in, folder: URL) {
            self.id = id
            self.peer = peer
            greeting = LinkKeys.greeting(pair, session: id)
            key = LinkKeys.data(pair, session: id, macPart: macPart)
            files = IncomingFiles(folder: folder)
        }
    }

    public private(set) var port: UInt16 = 0
    private let pair: Data, folder: URL, name: String, events: Events
    private var socket: Int32 = -1
    private var wake: [Int32] = [-1, -1]
    private var sessions: [Data: Session] = [:]
    private let lock = NSLock()
    // Under the lock: for the thread, from others.
    private var isStopped = false
    private var knocks: [(session: Data, peers: [sockaddr_in], until: Date)] = []
    private var found: [String] = []
    private var closing: [Data] = []
    private var takes = true
    private var offered: [LinkShelf.Thing]?
    // The thread's own.
    private var shelf = LinkShelf([], revision: 1)
    private var told: (id: UInt64, percent: Int) = (0, -1)
    private var gave = Date.distantPast

    /// `name`: what the phone calls this Mac.
    public init(pair: Data, port: UInt16, folder: URL, name: String, events: Events) throws {
        (self.pair, self.folder, self.name, self.events) = (pair, folder, name, events)
        socket = Darwin.socket(AF_INET, SOCK_DGRAM, 0)
        var size: Int32 = 2 << 20, on: Int32 = 1
        setsockopt(socket, SOL_SOCKET, SO_RCVBUF, &size, 4)
        setsockopt(socket, SOL_SOCKET, SO_NOSIGPIPE, &on, 4)
        var room: Int32 = 1 << 20
        setsockopt(socket, SOL_SOCKET, SO_SNDBUF, &room, 4)
        _ = fcntl(socket, F_SETFL, O_NONBLOCK)
        var address = Self.address("0.0.0.0", port)!
        guard withUnsafePointer(to: &address, { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(socket, $0, 16) } }) == 0, pipe(&wake) == 0 else {
            let error = POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
            Darwin.close(socket)
            throw error
        }
        var length = socklen_t(16)
        _ = withUnsafeMutablePointer(to: &address) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(socket, $0, &length) } }
        self.port = UInt16(bigEndian: address.sin_port)
        _ = fcntl(wake[0], F_SETFL, O_NONBLOCK)
    }

    public func start() { Thread.detachNewThread { [self] in run() } }

    public func stop() { tell { isStopped = true } }

    /// Off: the phone is told so when it sends something.
    func setTakes(_ takes: Bool) { tell { self.takes = takes } }

    /// What the phone may take from now on.
    func offer(_ things: [LinkShelf.Thing]) { tell { offered = things } }

    /// Tells the phone to stop sharing its screen.
    func close(_ session: Data) { tell { closing.append(session) } }

    /// Sends knocks to where the phone may be, so that a router lets its hello in.
    func knock(_ session: Data, at addresses: [String]) {
        let peers = addresses.prefix(8).compactMap(Self.address)
        tell { knocks.append((session, peers, Date().addingTimeInterval(8))) }
    }

    /// Asks these servers for this Mac's address on the internet. Takes up to a second.
    func publicAddresses(from servers: [String]) -> [String] {
        lock.withLock { found = [] }
        for server in servers {
            guard let peer = Self.resolve(server) else { continue }
            var question = Data([0, 1, 0, 0, 0x21, 0x12, 0xA4, 0x42])
            question.append(LinkKeys.random(12))
            send(question, to: peer)
        }
        for _ in 0..<20 {
            usleep(50_000)
            if lock.withLock({ found.count }) >= servers.count { break }
        }
        return lock.withLock { Array(Set(found)) }
    }

    private func tell(_ change: () -> Void) {
        lock.withLock(change)
        var byte: UInt8 = 1
        write(wake[1], &byte, 1)
    }

    // MARK: - The thread

    private func run() {
        var buffer = [UInt8](repeating: 0, count: 2048), activity: NSObjectProtocol?
        while true {
            let (stops, knocking) = lock.withLock { () -> (Bool, Bool) in
                knocks.removeAll { $0.until < Date() }
                return (isStopped, !knocks.isEmpty)
            }
            if stops { break }
            if let things = lock.withLock({ defer { offered = nil }; return offered }) { shelf = LinkShelf(things, revision: shelf.revision + 1) }
            for session in lock.withLock({ defer { closing = [] }; return closing }).compactMap({ sessions[$0] }) where session.state == .fine {
                (session.state, session.isTold, session.waiting) = (.closed, true, [:])
                session.files.giveUp()
                ack(session)
            }
            var waits = [pollfd(fd: socket, events: Int16(POLLIN), revents: 0), pollfd(fd: wake[0], events: Int16(POLLIN), revents: 0)]
            // Without a session nothing wakes this thread but a packet.
            let isOwing = sessions.values.contains { $0.unacked > 0 }
            // One ack for a few packets: it waits a moment for more of them.
            if poll(&waits, 2, isOwing ? 4 : knocking ? 200 : sessions.isEmpty ? -1 : 1000) == 0 {
                for session in sessions.values where session.unacked > 0 { ack(session) }
            }
            while read(wake[0], &buffer, 64) > 0 {}
            var isEmpty = false
            while !isEmpty {
                autoreleasepool {
                    for _ in 0..<64 {
                        var peer = sockaddr_in(), length = socklen_t(16)
                        let count = withUnsafeMutablePointer(to: &peer) {
                            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { recvfrom(socket, &buffer, buffer.count, 0, $0, &length) }
                        }
                        guard count > 0 else { isEmpty = true; break }
                        take(Data(buffer[..<count]), from: peer)
                    }
                }
            }
            if knocking { sendKnocks() }
            // Done, or the phone is gone.
            for (id, session) in sessions where session.heard.timeIntervalSinceNow < -30 {
                sessions[id] = nil
                // It broke off, but these are whole.
                if !session.isTold, !session.files.saved.isEmpty { events.files(session.files.saved) }
            }
            let isBusy = gave.timeIntervalSinceNow > -5 || sessions.values.contains { $0.hasData && !$0.files.isDone && $0.state == .fine }
            if isBusy, activity == nil {
                activity = ProcessInfo.processInfo.beginActivity(options: .userInitiated, reason: "Files from or for the phone")
            } else if !isBusy, let done = activity {
                ProcessInfo.processInfo.endActivity(done)
                activity = nil
            }
        }
        sessions = [:]
        Darwin.close(socket)
        wake.forEach { Darwin.close($0) }
        activity.map(ProcessInfo.processInfo.endActivity)
    }

    private func take(_ bytes: Data, from peer: sockaddr_in) {
        if bytes.count >= 20, bytes.big(at: 4) as UInt32 == 0x2112_A442, let address = Self.stunAnswer(bytes) {
            return lock.withLock { found.append(address) }
        }
        guard let packet = LinkPacket(bytes) else { return }
        switch packet.kind {
        case .hello:
            let known = sessions[packet.session]
            guard known != nil || sessions.count < 8,
                  let body = packet.body(known?.greeting ?? LinkKeys.greeting(pair, session: packet.session)) else { return }
            let session = known ?? Session(packet.session, pair: pair, peer: peer, folder: folder)
            if known == nil { session.files.screen = { [events] in events.screen(packet.session, $0) } }
            (session.peer, session.heard) = (peer, Date())
            sessions[packet.session] = session
            lock.withLock { knocks.removeAll { $0.session == packet.session } }
            send(LinkPacket.make(.welcome, session: session.id, number: .random(in: 0 ... .max),
                                 body: session.macPart + Data(name.utf8.prefix(200)), key: session.greeting), to: peer)
            if known == nil { events.phone(String(String(decoding: body, as: UTF8.self).prefix(60))) }
        case .data:
            guard let session = sessions[packet.session], let body = packet.body(session.key), body.count >= 8 else { return }
            // The phone may have changed to another network.
            if !sessions.values.contains(where: \.hasData) { IncomingFiles.tidy(folder) }
            (session.peer, session.heard, session.hasData) = (peer, Date(), true)
            if session.state == .fine, !lock.withLock({ takes }) { (session.state, session.isTold) = (.off, true) }
            session.echo = body.big(at: 4)
            session.unacked += 1
            add(Data(body.dropFirst(8)), at: body.big(at: 0), to: session)
            if session.unacked >= 16 || session.isTold { ack(session) }
        case .ask:
            guard let session = sessions[packet.session], let body = packet.body(session.key), !body.isEmpty else { return }
            (session.peer, session.heard) = (peer, Date())
            answer(body, session)
        default: return
        }
    }

    /// 0: what is there? 1: pieces of a thing. 2: the phone has it. An answer of 3: it is gone.
    private func answer(_ ask: Data, _ session: Session) {
        func reply(_ body: Data) {
            session.pieces += 1
            send(LinkPacket.make(.piece, session: session.id, number: session.pieces, body: body, key: session.key), to: session.peer)
        }
        switch ask[ask.startIndex] {
        case 0:
            var body = Data([0])
            body.add(big: shelf.revision)
            body.add(big: UInt32(shelf.list.count))
            reply(body)
        case 1 where ask.count >= 17:
            let id: UInt64 = ask.big(at: 1)
            gave = Date()
            for offset in stride(from: 13, to: ask.count - 3, by: 4).prefix(LinkShelf.most) {
                let number: UInt32 = ask.big(at: offset)
                var body = Data([1])
                body.add(big: id)
                guard let piece = shelf.piece(number, of: id) else {
                    body[0] = 3
                    return reply(body)
                }
                body.append(Data(ask.dropFirst(9).prefix(4)))
                body.add(big: number)
                reply(body + piece)
                guard let size = shelf.size(of: id), size > 0 else { continue }
                let percent = Int(min(100, UInt64(number) * UInt64(LinkShelf.pieceSize) * 100 / size))
                if told.id != id || percent > told.percent {
                    told = (id, percent)
                    events.giving(id, percent)
                }
            }
        case 2 where ask.count >= 9:
            reply(Data(ask.prefix(9)))
            let id: UInt64 = ask.big(at: 1)
            if shelf.size(of: id) != nil { events.given(id) }
        default: return
        }
    }

    private func add(_ part: Data, at number: UInt32, to session: Session) {
        guard session.state == .fine, number >= session.next, number - session.next < UInt32(Self.windowSize) else { return }
        session.waiting[number] = part
        do {
            while let part = session.waiting.removeValue(forKey: session.next) {
                try session.files.take(part)
                session.next += 1
            }
        } catch {
            session.state = error as? IncomingFiles.Failure == .noRoom ? .noRoom : .garbled
            session.waiting = [:]
            session.files.giveUp()
        }
        guard !session.isTold, session.files.isDone || session.state != .fine else { return }
        session.isTold = true
        if !session.files.saved.isEmpty { events.files(session.files.saved) }
        if let text = session.files.text, !text.isEmpty { events.text(text) }
    }

    /// The first part that is missing, the time of the part that came last, how many files are
    /// whole, the state, and a bit for each part after the missing one that is here.
    private func ack(_ session: Session) {
        session.unacked = 0
        var body = Data(capacity: 11 + Self.windowBytes)
        body.add(big: session.next)
        body.add(big: session.echo)
        body.add(big: UInt16(clamping: session.files.finished))
        body.append(session.state.rawValue)
        var bits = [UInt8](repeating: 0, count: Self.windowBytes)
        for number in session.waiting.keys {
            let bit = Int(number - session.next) - 1
            if bit >= 0 { bits[bit / 8] |= 1 << (bit % 8) }
        }
        body.append(contentsOf: bits)
        session.acks += 1
        send(LinkPacket.make(.ack, session: session.id, number: session.acks, body: body, key: session.key), to: session.peer)
    }

    private func sendKnocks() {
        for knock in lock.withLock({ knocks }) {
            let key = LinkKeys.greeting(pair, session: knock.session)
            for peer in knock.peers {
                send(LinkPacket.make(.knock, session: knock.session, number: .random(in: 0 ... .max), body: Data(), key: key), to: peer)
            }
        }
    }

    private func send(_ data: Data, to peer: sockaddr_in) {
        var peer = peer
        _ = data.withUnsafeBytes { bytes in
            withUnsafePointer(to: &peer) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { sendto(socket, bytes.baseAddress, bytes.count, 0, $0, 16) } }
        }
    }

    // MARK: - Addresses

    static func address(_ text: String) -> sockaddr_in? {
        let parts = text.split(separator: ":")
        guard parts.count == 2, let port = UInt16(parts[1]), port > 0 else { return nil }
        return address(String(parts[0]), port)
    }

    private static func address(_ ip: String, _ port: UInt16) -> sockaddr_in? {
        var address = sockaddr_in()
        address.sin_len = 16
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = port.bigEndian
        return inet_pton(AF_INET, ip, &address.sin_addr) == 1 ? address : nil
    }

    private static func resolve(_ server: String) -> sockaddr_in? {
        let parts = server.split(separator: ":").map(String.init)
        var hints = addrinfo(), list: UnsafeMutablePointer<addrinfo>?
        hints.ai_family = AF_INET
        hints.ai_socktype = SOCK_DGRAM
        guard parts.count == 2, getaddrinfo(parts[0], parts[1], &hints, &list) == 0, let list else { return nil }
        defer { freeaddrinfo(list) }
        return list.pointee.ai_addr.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee }
    }

    /// The address a STUN server saw (XOR-MAPPED-ADDRESS).
    static func stunAnswer(_ bytes: Data) -> String? {
        var offset = 20
        while offset + 4 <= bytes.count {
            let kind: UInt16 = bytes.big(at: offset), size = Int(bytes.big(at: offset + 2) as UInt16)
            if kind == 0x20, size == 8, offset + 12 <= bytes.count {
                let port = (bytes.big(at: offset + 6) as UInt16) ^ 0x2112, ip = (bytes.big(at: offset + 8) as UInt32) ^ 0x2112_A442
                return "\(ip >> 24).\(ip >> 16 & 255).\(ip >> 8 & 255).\(ip & 255):\(port)"
            }
            offset += 4 + (size + 3) & ~3
        }
        return nil
    }
}

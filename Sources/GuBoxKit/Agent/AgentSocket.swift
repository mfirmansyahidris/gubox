import Darwin
import Foundation

/// A socket file that only this user can open, for one request and its answer per connection.
/// Unlike a distributed notification, no other user or app gets to see what is sent.
public enum AgentSocket {
    public static let notch = folder.appendingPathComponent("notch.sock")
    public static let dashboard = folder.appendingPathComponent("dashboard.sock")

    private static var folder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("guBOX", isDirectory: true)
    }

    static let maxRequest = 64 * 1024

    /// Nil when the path is too long for a socket.
    static func withAddress<Result>(_ url: URL, _ body: (UnsafePointer<sockaddr>, socklen_t) -> Result) -> Result? {
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let path = Array(url.path.utf8CString)
        guard path.count <= MemoryLayout.size(ofValue: address.sun_path) else { return nil }
        withUnsafeMutableBytes(of: &address.sun_path) { room in path.withUnsafeBytes { room.copyMemory(from: $0) } }
        return withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { body($0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
    }

    static func open() -> Int32 {
        let descriptor = socket(AF_UNIX, SOCK_STREAM, 0)
        guard descriptor >= 0 else { return -1 }
        var on: Int32 = 1
        setsockopt(descriptor, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
        _ = fcntl(descriptor, F_SETFD, FD_CLOEXEC)
        return descriptor
    }

    @discardableResult
    static func send(_ value: some Encodable, to descriptor: Int32) -> Bool {
        guard var data = try? JSONEncoder().encode(value) else { return false }
        data.append(10)
        return data.withUnsafeBytes { bytes in
            var sent = 0
            while sent < bytes.count {
                let count = write(descriptor, bytes.baseAddress! + sent, bytes.count - sent)
                if count < 0, errno == EINTR { continue }
                guard count > 0 else { return false }
                sent += count
            }
            return true
        }
    }
}

/// Takes requests on the main thread, for as long as it exists.
@MainActor
public final class AgentListener {
    /// One request that waits for its answer.
    @MainActor
    public final class Call {
        public let request: AgentRequest
        /// The agent no longer waits.
        public var onGone: (() -> Void)?
        fileprivate var descriptor: Int32
        private var isAnswered = false

        fileprivate init(request: AgentRequest, descriptor: Int32) {
            self.request = request
            self.descriptor = descriptor
        }

        /// Only the first answer counts.
        public func answer(_ reply: AgentReply) {
            guard !isAnswered else { return }
            isAnswered = true
            onGone = nil
            if descriptor >= 0 { AgentSocket.send(reply, to: descriptor) }
        }

        fileprivate func closed() {
            descriptor = -1
            let gone = onGone
            onGone = nil
            if !isAnswered { gone?() }
        }
    }

    private let url: URL
    private let handler: (Call) -> Void
    private var source: DispatchSourceRead?
    private var connections: [Int32: (source: DispatchSourceRead, data: Data, call: Call?)] = [:]

    /// Nil when the socket can't be made.
    public init?(at url: URL, handler: @escaping (Call) -> Void) {
        self.url = url
        self.handler = handler
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let descriptor = AgentSocket.open()
        guard descriptor >= 0 else { return nil }
        // One left by a process that is gone, or by a copy that this one replaces.
        unlink(url.path)
        // Nobody can connect before `listen`, so nobody gets in before it is private. Not with
        // `umask`: that also changes the files other threads make meanwhile.
        guard AgentSocket.withAddress(url, { bind(descriptor, $0, $1) }) == 0, chmod(url.path, 0o600) == 0, listen(descriptor, 8) == 0 else { close(descriptor); return nil }
        _ = fcntl(descriptor, F_SETFL, O_NONBLOCK)
        let source = DispatchSource.makeReadSource(fileDescriptor: descriptor, queue: .main)
        source.setEventHandler { [weak self] in MainActor.assumeIsolated { self?.accept(on: descriptor) } }
        source.setCancelHandler { close(descriptor) }
        source.resume()
        self.source = source
    }

    /// Stops listening. Whoever still waits is told so by the closed connection.
    public func stop() {
        source?.cancel()
        source = nil
        for descriptor in connections.keys { drop(descriptor) }
        unlink(url.path)
    }

    private func accept(on listening: Int32) {
        let descriptor = Darwin.accept(listening, nil, nil)
        guard descriptor >= 0 else { return }
        var user: uid_t = 0, group: gid_t = 0, on: Int32 = 1
        guard getpeereid(descriptor, &user, &group) == 0, user == getuid(), connections.count < 32 else { close(descriptor); return }
        setsockopt(descriptor, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
        _ = fcntl(descriptor, F_SETFD, FD_CLOEXEC)
        let source = DispatchSource.makeReadSource(fileDescriptor: descriptor, queue: .main)
        source.setEventHandler { [weak self] in MainActor.assumeIsolated { self?.read(descriptor) } }
        source.setCancelHandler { close(descriptor) }
        connections[descriptor] = (source, Data(), nil)
        source.resume()
    }

    private func read(_ descriptor: Int32) {
        guard var connection = connections[descriptor] else { return }
        var bytes = [UInt8](repeating: 0, count: 16 * 1024)
        let count = Darwin.read(descriptor, &bytes, bytes.count)
        guard count > 0 else { return drop(descriptor) }
        // One request each; anything after it is not read.
        guard connection.call == nil else { return }
        connection.data.append(contentsOf: bytes.prefix(count))
        guard connection.data.count <= AgentSocket.maxRequest else { return drop(descriptor) }
        connections[descriptor] = connection
        guard let end = connection.data.firstIndex(of: 10) else { return }
        guard let request = try? JSONDecoder().decode(AgentRequest.self, from: connection.data[..<end]) else { return drop(descriptor) }
        let call = Call(request: request, descriptor: descriptor)
        connections[descriptor]?.call = call
        handler(call)
    }

    private func drop(_ descriptor: Int32) {
        guard let connection = connections.removeValue(forKey: descriptor) else { return }
        connection.source.cancel()
        connection.call?.closed()
    }
}

/// Asks another guBOX process for something.
public enum AgentClient {
    /// Waits for the answer off the calling thread, for `seconds` at most. Nil when nobody
    /// listens, it stopped, the time is over or the task was cancelled.
    public static func ask(_ request: AgentRequest, at url: URL, seconds: Int) async -> AgentReply? {
        let descriptor = AgentSocket.open()
        guard descriptor >= 0 else { return nil }
        guard AgentSocket.withAddress(url, { connect(descriptor, $0, $1) }) == 0, AgentSocket.send(request, to: descriptor) else {
            close(descriptor)
            return nil
        }
        return await withTaskCancellationHandler {
            await withCheckedContinuation { done in
                DispatchQueue.global(qos: .userInitiated).async {
                    let reply = receive(descriptor, seconds: seconds)
                    close(descriptor)
                    done.resume(returning: reply)
                }
            }
        } onCancel: {
            // The reader wakes up and closes it.
            shutdown(descriptor, SHUT_RDWR)
        }
    }

    private static func receive(_ descriptor: Int32, seconds: Int) -> AgentReply? {
        let end = Date().addingTimeInterval(TimeInterval(seconds))
        var data = Data(), bytes = [UInt8](repeating: 0, count: 16 * 1024)
        while true {
            let left = end.timeIntervalSinceNow
            guard left > 0 else { return nil }
            var wait = pollfd(fd: descriptor, events: Int16(POLLIN), revents: 0)
            let ready = poll(&wait, 1, Int32(min(left * 1000, 60_000)))
            if ready == 0 || (ready < 0 && errno == EINTR) { continue }
            guard ready > 0 else { return nil }
            let count = read(descriptor, &bytes, bytes.count)
            guard count > 0 else { return nil }
            data.append(contentsOf: bytes.prefix(count))
            if let line = data.firstIndex(of: 10) { return try? JSONDecoder().decode(AgentReply.self, from: data[..<line]) }
        }
    }
}

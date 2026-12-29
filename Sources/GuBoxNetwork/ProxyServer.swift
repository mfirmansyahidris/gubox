import Foundation
import Network
import Security

/// A proxy on this Mac only. A program told to use it sends its connections here; HTTPS is
/// opened with the recording's own certificate, noted, and sent on encrypted as usual.
///
/// Each HTTPS connection passes through a second listener inside this process, one per
/// host, because Network.framework can't start TLS on a connection already in use.
public final class ProxyServer {
    public private(set) var port: UInt16 = 0

    private let authority: CertificateAuthority
    private let queue = DispatchQueue(label: "proxy", qos: .userInitiated)
    private let finder = ProcessFinder()
    private var listener: NWListener?
    private var hosts: [String: HostListener] = [:]
    private var links: [ObjectIdentifier: NWConnection] = [:]
    /// The program behind each connection to a host listener, by that connection's port.
    private var clients: [UInt16: String] = [:]
    private var knownHosts = Set<String>()
    private var nextID = 0

    private let changes = Changes()

    private final class HostListener {
        let listener: NWListener
        var port: NWEndpoint.Port?
        var waiting: [(NWEndpoint.Port?) -> Void] = []
        init(_ listener: NWListener) { self.listener = listener }
    }

    public init(authority: CertificateAuthority) { self.authority = authority }

    /// The launched program, so its connections are recognised faster.
    public func setRoot(_ pid: pid_t) { queue.async { self.finder.root = pid } }

    /// Entries added or changed since the last call, oldest first.
    public func takeChanges() -> [Entry] { changes.take() }

    public func start() async throws {
        let listener = try NWListener(using: Self.localParameters(tls: nil))
        self.listener = listener
        listener.newConnectionHandler = { [weak self] in self?.accept($0) }
        port = try await withCheckedThrowingContinuation { continuation in
            listener.stateUpdateHandler = { [weak listener] state in
                switch state {
                case .ready: continuation.resume(returning: listener?.port?.rawValue ?? 0)
                case .failed(let error): continuation.resume(throwing: error)
                default: return
                }
                listener?.stateUpdateHandler = nil   // only the first answer counts
            }
            listener.start(queue: queue)
        }
    }

    /// Closes the proxy and every connection through it.
    public func stop() {
        queue.sync {
            listener?.cancel()
            listener = nil
            hosts.values.forEach { $0.listener.cancel() }
            hosts = [:]
            links.values.forEach { $0.forceCancel() }
            links = [:]
        }
    }

    // MARK: - Connections from programs

    private func accept(_ client: NWConnection) {
        open(client) { [weak self] state in
            guard let self else { return }
            if case .ready = state { readProxyRequest(client, Data()) }
            if case .failed = state { close(client) }
        }
    }

    private func readProxyRequest(_ client: NWConnection, _ soFar: Data) {
        client.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            let head = soFar + (data ?? Data())
            guard let end = head.range(of: Data("\r\n\r\n".utf8)) else {
                if isComplete || error != nil || head.count > 65_536 { return close(client) }
                return readProxyRequest(client, head)
            }
            let lines = String(decoding: head[..<end.lowerBound], as: UTF8.self).components(separatedBy: "\r\n")
            let start = lines[0].split(separator: " ")
            guard start.count == 3 else { return close(client) }
            let process = finder.name(ofPort: Self.port(of: client.endpoint), connectedTo: port)
            if start[0] == "CONNECT" {
                guard let (host, port) = Self.split(String(start[1]), defaultPort: 443) else { return close(client) }
                client.send(content: Data("HTTP/1.1 200 Connection Established\r\n\r\n".utf8), completion: .contentProcessed { [weak self] error in
                    guard error == nil else { self?.close(client); return }
                    self?.readTunnelStart(client, host, port, process)
                })
            } else {
                plainRequest(client, start.map(String.init), Array(lines.dropFirst()), rest: head[end.upperBound...], process)
            }
        }
    }

    /// http:// without encryption: one request per connection, passed on in the usual form.
    private func plainRequest(_ client: NWConnection, _ start: [String], _ headers: [String], rest: Data, _ process: String) {
        guard let url = URLComponents(string: start[1]), url.scheme == "http", let host = url.host, !host.isEmpty else { return close(client) }
        let port = url.port ?? 80
        let path = (url.percentEncodedPath.isEmpty ? "/" : url.percentEncodedPath) + (url.percentEncodedQuery.map { "?" + $0 } ?? "")
        let kept = headers.filter { line in
            !["proxy-connection:", "connection:", "keep-alive:"].contains { line.lowercased().hasPrefix($0) }
        }
        let head = (["\(start[0]) \(path) \(start[2])"] + kept + ["Connection: close", "", ""]).joined(separator: "\r\n")
        let server = NWConnection(host: Self.nwHost(host), port: Self.nwPort(port), using: outgoing(tls: nil))
        connect(client, server, host, port, process, first: Data(head.utf8) + rest)
    }

    private func readTunnelStart(_ client: NWConnection, _ host: String, _ port: Int, _ process: String) {
        client.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] data, _, _, error in
            guard let self else { return }
            guard let data, !data.isEmpty, error == nil else { return close(client) }
            guard data.first == 0x16 else {   // not TLS (SSH, for example): passed on unread
                let server = NWConnection(host: Self.nwHost(host), port: Self.nwPort(port), using: outgoing(tls: nil))
                return passUnread(client, server, host, port, process, first: data)
            }
            withHostListener(host, port) { [weak self] local in
                guard let self, let local else { self?.close(client); return }
                let bridge = NWConnection(host: "127.0.0.1", port: local, using: .tcp)
                open(bridge) { [weak self] state in
                    guard let self else { return }
                    switch state {
                    case .ready:
                        if let endpoint = bridge.currentPath?.localEndpoint { clients[Self.port(of: endpoint)] = process }
                        bridge.send(content: data, completion: .contentProcessed { _ in })
                        pump(client, bridge)
                        pump(bridge, client)
                    case .failed: close(client); close(bridge)
                    default: break
                    }
                }
            }
        }
    }

    // MARK: - Opened HTTPS

    private func withHostListener(_ host: String, _ port: Int, _ use: @escaping (NWEndpoint.Port?) -> Void) {
        let key = "\(host):\(port)"
        if let known = hosts[key] {
            if let port = known.port { use(port) } else { known.waiting.append(use) }
            return
        }
        guard let identity = try? authority.identity(for: host), let local = sec_identity_create(identity) else { return use(nil) }
        let tls = NWProtocolTLS.Options()
        sec_protocol_options_set_local_identity(tls.securityProtocolOptions, local)
        sec_protocol_options_add_tls_application_protocol(tls.securityProtocolOptions, "http/1.1")
        guard let listener = try? NWListener(using: Self.localParameters(tls: tls)) else { return use(nil) }
        let entry = HostListener(listener)
        entry.waiting = [use]
        hosts[key] = entry
        listener.newConnectionHandler = { [weak self] in self?.acceptOpened($0, host, port) }
        listener.stateUpdateHandler = { [weak self] state in
            switch state {
            case .ready: entry.port = listener.port
            case .failed, .cancelled: self?.hosts[key] = nil
            default: return
            }
            let waiting = entry.waiting
            entry.waiting = []
            waiting.forEach { $0(entry.port) }
        }
        listener.start(queue: queue)
    }

    private func acceptOpened(_ client: NWConnection, _ host: String, _ port: Int) {
        let local = Self.port(of: client.endpoint)
        var opened = false
        open(client) { [weak self] state in
            guard let self else { return }
            switch state {
            case .ready:
                opened = true
                let process = clients.removeValue(forKey: local) ?? "Unknown"
                let server = NWConnection(host: Self.nwHost(host), port: Self.nwPort(port), using: outgoing(tls: .init()))
                connect(client, server, host, port, process, first: nil)
            case .failed(let error):
                if !opened {
                    let process = clients.removeValue(forKey: local) ?? "Unknown"
                    var refused = false
                    if case .tls = error { refused = true }
                    addConnection(process, host, port, failure: refused ? "Certificate not accepted" : "Closed early")
                }
                close(client)
            default: break
            }
        }
    }

    /// Joins a program's connection to the real server and notes the requests passing by.
    private func connect(_ client: NWConnection, _ server: NWConnection, _ host: String, _ port: Int, _ process: String, first: Data?) {
        let exchange = Exchange { [weak self] line in
            self?.newEntry(process, host, port, method: line.method, path: line.path, address: Self.address(of: server))
        } update: { [weak self] in self?.changes.note($0) }
        var isReady = false
        open(server) { [weak self] state in
            guard let self else { return }
            switch state {
            case .ready:
                isReady = true
                if let first {
                    exchange.requests.feed(first)
                    server.send(content: first, completion: .contentProcessed { _ in })
                }
                pump(client, server, look: { exchange.requests.feed($0) })
                pump(server, client, onEnd: { exchange.close() }, look: { exchange.answers.feed($0) })
            case .waiting(let error), .failed(let error):
                if isReady { exchange.close() } else { addConnection(process, host, port, failure: Self.describe(error)) }
                close(server)
                close(client)
            case .cancelled:
                exchange.close()
            default: break
            }
        }
    }

    private func passUnread(_ client: NWConnection, _ server: NWConnection, _ host: String, _ port: Int, _ process: String, first: Data) {
        var isReady = false
        open(server) { [weak self] state in
            guard let self else { return }
            switch state {
            case .ready:
                isReady = true
                addConnection(process, host, port, address: Self.address(of: server))
                server.send(content: first, completion: .contentProcessed { _ in })
                pump(client, server)
                pump(server, client)
            case .waiting(let error), .failed(let error):
                if !isReady { addConnection(process, host, port, failure: Self.describe(error)) }
                close(server)
                close(client)
            default: break
            }
        }
    }

    // MARK: - Moving bytes

    /// Copies one direction. Reads again only once the last piece is sent, so a slow
    /// reader never fills the memory.
    private func pump(_ from: NWConnection, _ to: NWConnection, onEnd: (() -> Void)? = nil, look: ((Data) -> Void)? = nil) {
        from.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            if let data, !data.isEmpty {
                look?(data)
                to.send(content: data, completion: .contentProcessed { [weak self] failure in
                    guard let self else { return }
                    if failure != nil || error != nil {
                        onEnd?()
                        close(from)
                        close(to)
                    } else if isComplete {
                        finish(from, to, onEnd)
                    } else {
                        pump(from, to, onEnd: onEnd, look: look)
                    }
                })
            } else if error != nil {
                onEnd?()
                close(from)
                close(to)
            } else if isComplete {
                finish(from, to, onEnd)
            } else {
                pump(from, to, onEnd: onEnd, look: look)
            }
        }
    }

    /// One side finished sending: tells the other, and closes both once both have.
    private func finish(_ from: NWConnection, _ to: NWConnection, _ onEnd: (() -> Void)?) {
        onEnd?()
        to.send(content: nil, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { [weak self] _ in
            guard let self else { return }
            if finished.remove(ObjectIdentifier(to)) != nil {
                close(from)
                close(to)
            } else if links[ObjectIdentifier(from)] != nil {
                finished.insert(ObjectIdentifier(from))
            }
        })
    }
    private var finished = Set<ObjectIdentifier>()

    private func open(_ connection: NWConnection, _ onState: @escaping (NWConnection.State) -> Void) {
        links[ObjectIdentifier(connection)] = connection
        connection.stateUpdateHandler = { state in
            onState(state)
            // The handlers hold the connections of a pair; letting go here frees them.
            if case .cancelled = state { connection.stateUpdateHandler = nil }
        }
        connection.start(queue: queue)
    }

    private func close(_ connection: NWConnection) {
        links[ObjectIdentifier(connection)] = nil
        finished.remove(ObjectIdentifier(connection))
        connection.cancel()
    }

    // MARK: - Entries

    private func newEntry(_ process: String, _ host: String, _ port: Int, method: String?, path: String, address: String) -> Entry {
        let entry = Entry(
            id: nextID, start: Date(), process: process, method: method, host: host, path: path, port: port,
            address: address, status: nil, duration: nil, size: 0, failure: nil, isNewHost: knownHosts.insert(host).inserted)
        nextID += 1
        changes.note(entry)
        return entry
    }

    private func addConnection(_ process: String, _ host: String, _ port: Int, address: String = "", failure: String? = nil) {
        var entry = newEntry(process, host, port, method: nil, path: "", address: address)
        guard let failure else { return }
        entry.failure = failure
        changes.note(entry)
    }

    // MARK: - Helpers

    /// Only programs on this Mac can connect.
    private static func localParameters(tls: NWProtocolTLS.Options?) -> NWParameters {
        let parameters = NWParameters(tls: tls, tcp: tcp())
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        return parameters
    }

    private func outgoing(tls: NWProtocolTLS.Options?) -> NWParameters {
        if let tls {
            sec_protocol_options_add_tls_application_protocol(tls.securityProtocolOptions, "http/1.1")
        }
        let parameters = NWParameters(tls: tls, tcp: Self.tcp())
        parameters.preferNoProxies = true
        return parameters
    }

    private static func tcp() -> NWProtocolTCP.Options {
        let options = NWProtocolTCP.Options()
        options.noDelay = true
        options.connectionTimeout = 30
        return options
    }

    private static func port(of endpoint: NWEndpoint) -> UInt16 {
        if case .hostPort(_, let port) = endpoint { return port.rawValue }
        return 0
    }

    private static func address(of connection: NWConnection) -> String {
        guard case .hostPort(let host, _)? = connection.currentPath?.remoteEndpoint else { return "" }
        return String("\(host)".prefix { $0 != "%" })
    }

    private static func nwHost(_ host: String) -> NWEndpoint.Host { NWEndpoint.Host(host) }
    private static func nwPort(_ port: Int) -> NWEndpoint.Port { NWEndpoint.Port(rawValue: UInt16(clamping: port)) ?? 443 }

    static func split(_ target: String, defaultPort: Int) -> (String, Int)? {
        if target.hasPrefix("["), let end = target.firstIndex(of: "]") {   // [2001:db8::1]:443
            let host = String(target[target.index(after: target.startIndex)..<end])
            return (host, Int(target[target.index(after: end)...].dropFirst()) ?? defaultPort)
        }
        let parts = target.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count <= 2, !parts[0].isEmpty else { return nil }
        guard parts.count == 2 else { return (target, defaultPort) }
        guard let port = Int(parts[1]), (1...65_535).contains(port) else { return nil }
        return (String(parts[0]), port)
    }

    private static func describe(_ error: NWError) -> String {
        switch error {
        case .dns: "Domain not found"
        case .tls: "Server's certificate or TLS failed"
        case .posix(let code) where code == .ECONNREFUSED: "Connection refused"
        case .posix(let code) where code == .ETIMEDOUT: "Timed out"
        default: "Can't connect"
        }
    }
}

/// The requests of one connection and their answers, which come back in the same order.
private final class Exchange {
    let requests = HTTPParser(.request)
    let answers = HTTPParser(.response)
    private var open: [Entry] = []
    private let update: (Entry) -> Void

    init(begin: @escaping ((method: String, path: String)) -> Entry?, update: @escaping (Entry) -> Void) {
        self.update = update
        requests.onStart = { [unowned self] line in
            let parts = line.split(separator: " ")
            guard parts.count >= 2 else { return true }
            // What follows "?" can hold keys and other secrets, so it is dropped here.
            let path = String(parts[1].prefix { $0 != "?" }.prefix(2_000))
            if let entry = begin((String(parts[0]), path)) { open.append(entry) }
            return true
        }
        answers.onStart = { [unowned self] line in
            let status = HTTPParser.status(line)
            guard !open.isEmpty, status == 101 || status >= 200 else { return true }
            open[0].status = status
            if status == 101 {   // the connection becomes a WebSocket
                requests.stopParsing()
                answers.stopParsing()
                finish()
                return false
            }
            update(open[0])
            return open[0].method != "HEAD"
        }
        answers.onBody = { [unowned self] bytes in if !open.isEmpty { open[0].size += bytes } }
        answers.onEnd = { [unowned self] in finish() }
    }

    private func finish(failure: String? = nil) {
        guard !open.isEmpty else { return }
        var entry = open.removeFirst()
        entry.duration = Date().timeIntervalSince(entry.start)
        entry.failure = failure
        update(entry)
    }

    /// The connection ended. Requests still waiting for their answer won't get it.
    func close() {
        answers.close()
        while !open.isEmpty { finish(failure: "Connection closed") }
    }
}

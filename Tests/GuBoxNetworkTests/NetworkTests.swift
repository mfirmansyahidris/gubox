import XCTest
@testable import GuBoxNetwork

final class NetworkTests: XCTestCase {
    /// Feeds the text in pieces of every size and returns what the parser reported.
    private func parse(_ text: String, _ kind: HTTPParser.Kind, close: Bool = false, noBody: Bool = false) -> Set<[String]> {
        var results = Set<[String]>()
        let bytes = Data(text.utf8)
        for size in [1, 2, 3, 7, 64, bytes.count] {
            let parser = HTTPParser(kind)
            var seen: [String] = [], body = 0
            parser.onStart = { seen.append($0); return !noBody }
            parser.onBody = { body += $0 }
            parser.onEnd = { seen.append("end \(body)"); body = 0 }
            var start = 0
            while start < bytes.count { parser.feed(bytes[start..<min(start + size, bytes.count)]); start += size }
            if close { parser.close() }
            results.insert(seen)
        }
        return results
    }

    func testRequestsOnOneConnection() {
        let text = "GET /a HTTP/1.1\r\nHost: x\r\n\r\nPOST /b HTTP/1.1\r\nCONTENT-LENGTH: 5\r\n\r\nhelloGET /c HTTP/1.1\r\n\r\n"
        XCTAssertEqual(parse(text, .request), [["GET /a HTTP/1.1", "end 0", "POST /b HTTP/1.1", "end 5", "GET /c HTTP/1.1", "end 0"]])
    }

    func testChunkedAnswerThenNext() {
        let text = "HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n5;x=1\r\nhello\r\nA\r\n0123456789\r\n0\r\nT: 1\r\n\r\nHTTP/1.1 304 No\r\nContent-Length: 9\r\n\r\n"
        XCTAssertEqual(parse(text, .response), [["HTTP/1.1 200 OK", "end 15", "HTTP/1.1 304 No", "end 0"]])
    }

    func testAnswerWithoutLengthEndsAtClose() {
        XCTAssertEqual(parse("HTTP/1.1 200 OK\r\n\r\nabc", .response, close: true), [["HTTP/1.1 200 OK", "end 3"]])
    }

    func testContinueAndHead() {
        XCTAssertEqual(parse("HTTP/1.1 100 Continue\r\n\r\nHTTP/1.1 200 OK\r\nContent-Length: 2\r\n\r\nok", .response),
                       [["HTTP/1.1 100 Continue", "HTTP/1.1 200 OK", "end 2"]])
        XCTAssertEqual(parse("HTTP/1.1 200 OK\r\nContent-Length: 99\r\n\r\n", .response, noBody: true), [["HTTP/1.1 200 OK", "end 0"]])
    }

    func testNotHTTP() {
        XCTAssertEqual(parse("SSH-2.0-x\r\n\r\nGET / HTTP/1.1\r\n\r\n", .request), [[]])
    }

    private func entry(_ id: Int, _ method: String? = "GET", host: String = "github.com", status: Int? = 200, age: TimeInterval = 0, new: Bool = false) -> Entry {
        Entry(id: id, start: Date(timeIntervalSince1970: 1_000 - age), process: "curl", method: method, host: host, path: "/a", port: 443,
              address: "20.205.243.166", status: status, duration: 0.1, size: 1, failure: nil, isNewHost: new)
    }

    func testFilter() {
        let now = Date(timeIntervalSince1970: 1_000)
        func check(_ entry: Entry, _ change: (inout EntryFilter) -> Void) -> Bool {
            var filter = EntryFilter()
            change(&filter)
            return filter.matches(entry, now: now)
        }
        XCTAssertTrue(check(entry(0)) { $0.url = "GitHub" })
        XCTAssertFalse(check(entry(0)) { $0.url = "-github" })
        XCTAssertTrue(check(entry(0)) { $0.url = "-" })
        XCTAssertTrue(check(entry(0)) { $0.address = "20.205." })
        XCTAssertFalse(check(entry(0)) { $0.address = "205" })
        XCTAssertFalse(check(entry(0)) { $0.port = "44" })
        XCTAssertTrue(check(entry(0, "PUT")) { $0.kinds = [.other] })
        XCTAssertTrue(check(entry(0, nil)) { $0.kinds = [.get, .connection] })
        XCTAssertFalse(check(entry(0)) { $0.kinds = [.post] })
        XCTAssertTrue(check(entry(0, status: 401)) { $0.errorsOnly = true })
        XCTAssertFalse(check(entry(0)) { $0.newHostsOnly = true })
        XCTAssertFalse(check(entry(0, age: 6)) { $0.seconds = 5 })
    }

    func testLogReplacesAndDropsOldest() {
        var log = RequestLog(limit: 100)
        for id in 0..<250 { log.apply(entry(id, status: nil)) }
        log.apply(entry(249, status: 404))
        XCTAssertEqual(log[id: 249]?.status, 404)
        XCTAssertLessThan(log.entries.count, 110)
        XCTAssertNil(log[id: 0])
        log.apply(entry(0))   // a late answer to a dropped line
        XCTAssertNil(log[id: 0])
        log.clear()
        log.apply(entry(240))   // a late answer to a cleared line
        XCTAssertTrue(log.entries.isEmpty)
        log.apply(entry(250))
        XCTAssertEqual(log.entries.map(\.id), [250])
    }

    func testTargets() {
        XCTAssertEqual(ProxyServer.split("a.com:8443", defaultPort: 443)?.1, 8443)
        XCTAssertEqual(ProxyServer.split("[::1]:443", defaultPort: 443)?.0, "::1")
        XCTAssertNil(ProxyServer.split("a.com:99999", defaultPort: 443))
        XCTAssertEqual(Recording.quoted("it's"), "'it'\\''s'")
    }

    // MARK: - The whole Mac

    /// A greeting as programs send it, with the domain after another extension.
    private func greeting(_ domain: String, padding: Int = 0) -> [UInt8] {
        func sized(_ bytes: [UInt8], _ size: Int) -> [UInt8] { (0..<size).reversed().map { UInt8(bytes.count >> ($0 * 8) & 255) } + bytes }
        let name = [0, 0] + sized(sized([0] + sized(Array(domain.utf8), 2), 2), 2)
        let extra = [0, 21] + sized([UInt8](repeating: 0, count: padding), 2)
        let body: [UInt8] = [3, 3] + [UInt8](repeating: 7, count: 32) + sized([1, 2, 3], 1) + sized([19, 1], 2) + sized([0], 1) + sized(extra + name, 2)
        return [1] + sized(body, 3)
    }

    private func records(_ bytes: [UInt8], of size: Int) -> [UInt8] {
        stride(from: 0, to: bytes.count, by: size).flatMap { start -> [UInt8] in
            let part = bytes[start..<min(start + size, bytes.count)]
            return [0x16, 3, 1, UInt8(part.count >> 8), UInt8(part.count & 255)] + part
        }
    }

    func testDomainFromGreeting() {
        for (padding, record) in [(0, 16_000), (1_700, 16_000), (1_700, 500)] {
            let bytes = records(greeting("www.example.com", padding: padding), of: record)
            for size in [1, 100, 1_300, bytes.count] {
                var hello = TLSHello()
                for start in stride(from: 0, to: bytes.count, by: size) {
                    XCTAssertFalse(hello.isDone)
                    bytes[start..<min(start + size, bytes.count)].withUnsafeBytes { hello.feed($0) }
                }
                XCTAssertTrue(hello.isDone)
                XCTAssertEqual(hello.domain, "www.example.com")
            }
        }
    }

    func testGreetingWithoutDomain() {
        for bytes in [Array("SSH-2.0-x\r\n".utf8), records([UInt8](repeating: 1, count: 4) + [9, 9], of: 99), records([2, 0, 0, 1, 0], of: 99)] {
            var hello = TLSHello()
            bytes.withUnsafeBytes { hello.feed($0) }
            XCTAssertNil(hello.domain)
        }
        // Every possible cut of a valid greeting, with a length that claims it is complete.
        let whole = greeting("a.example")
        for end in 4..<whole.count {
            let cut = [1, 0, UInt8((end - 4) >> 8), UInt8((end - 4) & 255)] + whole[4..<end]
            var hello = TLSHello()
            records(cut, of: 9_999).withUnsafeBytes { hello.feed($0) }
            XCTAssertNotEqual(hello.domain, "a.example")
        }
    }

    /// A server on this Mac that sends back what it gets, then how much that was.
    private func echo() throws -> (port: UInt16, close: () -> Void) {
        let server = socket(AF_INET, SOCK_STREAM, 0)
        var address = ConnectionRelay.address(UInt32(INADDR_LOOPBACK).bigEndian, 0)
        XCTAssertEqual(ConnectionRelay.with(&address) { Darwin.bind(server, $0, $1) }, 0)
        listen(server, 1_024)
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        _ = withUnsafeMutablePointer(to: &address) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(server, $0, &length) } }
        Thread.detachNewThread {
            while case let client = accept(server, nil, nil), client >= 0 {
                Thread.detachNewThread {
                    var bytes = [UInt8](repeating: 0, count: 30_000), on: Int32 = 1
                    setsockopt(client, SOL_SOCKET, SO_NOSIGPIPE, &on, 4)
                    while case let count = read(client, &bytes, bytes.count), count > 0 {
                        var sent = 0
                        while sent < count, case let part = bytes[sent..<count].withUnsafeBytes({ write(client, $0.baseAddress, $0.count) }), part > 0 { sent += part }
                    }
                    _ = write(client, "end", 3)
                    close(client)
                }
            }
        }
        return (address.sin_port.byteSwapped, { close(server) })
    }

    private func dial(_ port: UInt16) -> Int32 {
        let client = socket(AF_INET, SOCK_STREAM, 0)
        var address = ConnectionRelay.address(UInt32(INADDR_LOOPBACK).bigEndian, port), on: Int32 = 1
        setsockopt(client, SOL_SOCKET, SO_NOSIGPIPE, &on, 4)
        XCTAssertEqual(ConnectionRelay.with(&address) { connect(client, $0, $1) }, 0)
        return client
    }

    private func readAll(_ client: Int32, slowly: Bool = false) -> [UInt8] {
        var result: [UInt8] = [], bytes = [UInt8](repeating: 0, count: 65_536)
        while case let count = read(client, &bytes, bytes.count), count > 0 {
            result += bytes[..<count]
            if slowly { usleep(500) }
        }
        return result
    }

    func testRelayPassesEverythingOn() throws {
        let server = try echo()
        defer { server.close() }
        let relay = ConnectionRelay { ConnectionRelay.address(UInt32(INADDR_LOOPBACK).bigEndian, server.port) }
        try relay.start()
        let hello = records(greeting("big.example"), of: 16_000)
        let sent = hello + (0..<8_000_000).map { UInt8(truncatingIfNeeded: $0 &* 31 >> 3) }
        let client = dial(relay.port)
        // Sends all of it first, so the relay must hold back a sender whose reader is slow.
        Thread.detachNewThread {
            var place = 0
            while place < sent.count, case let part = sent[place...].withUnsafeBytes({ write(client, $0.baseAddress, $0.count) }), part > 0 { place += part }
            shutdown(client, SHUT_WR)
        }
        usleep(200_000)
        let received = readAll(client, slowly: true)
        close(client)
        XCTAssertTrue(received == sent + Array("end".utf8))
        usleep(100_000)
        var log = RequestLog()
        relay.takeChanges().forEach { log.apply($0) }
        relay.stop()
        XCTAssertEqual(log.entries.map(\.host), ["big.example"])
        XCTAssertEqual(log.entries.first?.process, ProcessFinder.name(of: getpid()))
        XCTAssertEqual(log.entries.first?.size, received.count)
        XCTAssertNotNil(log.entries.first?.duration)
        XCTAssertNil(log.entries.first?.failure)
    }

    func testRelayRefusedUnknownAndStop() throws {
        let server = try echo()
        var target: UInt16? = 1   // nothing listens there
        let relay = ConnectionRelay { target.map { ConnectionRelay.address(UInt32(INADDR_LOOPBACK).bigEndian, $0) } }
        try relay.start()
        var client = dial(relay.port)
        XCTAssertEqual(readAll(client), [])
        close(client)
        target = nil
        client = dial(relay.port)
        XCTAssertEqual(readAll(client), [])
        close(client)
        target = server.port
        client = dial(relay.port)
        let hello = records(greeting("open.example"), of: 16_000)
        _ = hello.withUnsafeBytes { write(client, $0.baseAddress, $0.count) }
        usleep(200_000)
        relay.stop()   // ends a connection that is still open
        XCTAssertEqual(readAll(client), hello)
        close(client)
        server.close()
        var log = RequestLog()
        relay.takeChanges().forEach { log.apply($0) }
        XCTAssertEqual(log.entries.map(\.host), ["127.0.0.1", "open.example"])
        XCTAssertEqual(log.entries.map(\.failure), ["Connection refused", nil])
        XCTAssertFalse(log.entries.contains { $0.duration == nil })
    }

    func testConnectionTableFindsThisProgram() throws {
        let server = try echo()
        defer { server.close() }
        let client = dial(server.port)
        defer { close(client) }
        var own = sockaddr_in(), length = socklen_t(MemoryLayout<sockaddr_in>.size)
        _ = withUnsafeMutablePointer(to: &own) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(client, $0, &length) } }
        let owner = ConnectionTable.current(to: server.port)[.init(address: own.sin_addr.s_addr, port: own.sin_port.byteSwapped)]
        XCTAssertEqual(owner?.pid, getpid())
        XCTAssertEqual(owner?.port, server.port)
        XCTAssertEqual(owner?.address, UInt32(INADDR_LOOPBACK).bigEndian)
    }

    /// The administrator's part, with a stand-in for pfctl, so nothing on the Mac changes.
    func testRulesGoWhenTheAppDoes() throws {
        let folder = Recording.newFolder()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let log = folder.appending(path: "log").path
        for hangs in [false, true] {
            try? FileManager.default.removeItem(atPath: log)
            let life = folder.appending(path: "life\(hangs)").path, ready = folder.appending(path: "ready\(hangs)").path
            XCTAssertEqual(mkfifo(life, 0o600) + mkfifo(ready, 0o600), 0)
            let pipe = open(life, O_RDWR | O_NONBLOCK | O_CLOEXEC)
            let script = Redirect.script(port: 5_000, life: life, ready: ready, app: getpid()).replacingOccurrences(of: "-t 10", with: "-t 2")
            let stand = "pfctl() { case \"$*\" in -E) echo 'Token : 42';; *-f*) cat >/dev/null; echo load >> '\(log)';; *) echo \"$*\" >> '\(log)';; esac; }\n"
            let process = Process()
            process.executableURL = URL(filePath: "/bin/bash")
            process.arguments = ["-c", stand + script]
            try process.run()
            var reader: Int32 = -1
            for _ in 0..<100 where reader < 0 { reader = open(ready, O_WRONLY | O_NONBLOCK | O_CLOEXEC); usleep(20_000) }
            XCTAssertGreaterThanOrEqual(reader, 0)
            for _ in 0..<3 { _ = write(pipe, ".", 1); usleep(900_000) }   // longer than the limit in all
            XCTAssertTrue(process.isRunning)
            XCTAssertEqual(try String(contentsOfFile: log, encoding: .utf8), "load\n")
            if !hangs { close(pipe) }
            let start = Date()
            process.waitUntilExit()
            XCTAssertLessThan(-start.timeIntervalSinceNow, hangs ? 3 : 0.5)
            XCTAssertEqual(try String(contentsOfFile: log, encoding: .utf8), "load\n-a com.apple/gubox-network -F all\n-X 42\n")
            if hangs { close(pipe) }
            close(reader)
        }
    }

    /// The same launcher without the administrator part, so no dialog appears.
    func testLauncherPassesTheScriptOn() throws {
        let launcher = Redirect.launcher.replacingOccurrences(of: " with administrator privileges", with: "")
        XCTAssertNotEqual(launcher, Redirect.launcher)
        let text = "a 'quoted' \"line\"\nand $another \\\\ one"
        let process = Process(), output = Pipe()
        process.executableURL = URL(filePath: "/usr/bin/osascript")
        process.arguments = ["-e", launcher, "exec /bin/bash -c " + Recording.quoted("printf %s " + Recording.quoted(text))]
        process.standardOutput = output
        try process.run()
        let result = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0)
        XCTAssertEqual(result.replacingOccurrences(of: "\r", with: "\n"), text + "\n")
    }

    func testRulesAreValid() throws {
        // Only reads the text; adds nothing and needs no administrator.
        let process = Process(), input = Pipe(), output = Pipe()
        process.executableURL = URL(filePath: "/sbin/pfctl")
        process.arguments = ["-n", "-v", "-f", "-"]
        process.standardInput = input
        process.standardOutput = output
        process.standardError = output
        try process.run()
        input.fileHandleForWriting.write(Data((Redirect.rules(port: 5_000) + "\n").utf8))
        try input.fileHandleForWriting.close()
        let text = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        if text.contains("Permission denied") { throw XCTSkip("pfctl needs the administrator here") }
        XCTAssertFalse(text.contains("syntax error"), text)
    }
}

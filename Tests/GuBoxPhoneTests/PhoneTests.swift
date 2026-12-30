import Foundation
import Testing
import GuBoxKit
@testable import GuBoxPhone

private func file(_ data: Data) throws -> FileHandle {
    let place = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try data.write(to: place)
    defer { try? FileManager.default.removeItem(at: place) }
    return try FileHandle(forReadingFrom: place)
}

private func bytes(_ count: Int) -> Data { Data((0..<count).map { UInt8(truncatingIfNeeded: $0 &* 31 &+ $0 >> 8) }) }

private func open(_ phone: FakePhone) throws -> PhoneFiles {
    let device = MTPDevice(phone)
    try device.open()
    return try PhoneFiles(device)
}

@Suite struct PhoneFilesTests {
    @Test(arguments: [true, false]) func readsFolders(hasPropertyLists: Bool) throws {
        let phone = FakePhone()
        phone.hasPropertyLists = hasPropertyLists
        let camera = phone.add("Camera", nil, in: phone.add("DCIM", nil))
        phone.add("Foto é.jpg", bytes(3_000_000), in: camera)
        let files = try open(phone)
        #expect(try files.children(of: []).map(\.name) == ["DCIM"])
        let photo = try #require(try files.children(of: ["DCIM", "Camera"]).first)
        #expect(photo.size == 3_000_000 && !photo.isFolder)
        #expect(photo.modified.map(MTPDate.text) == "20261230T101500")
        // Finder writes é as e and an accent.
        #expect(try files.read(["DCIM", "Camera", "Foto e\u{301}.jpg"], from: 2_999_990, count: 100) == bytes(3_000_000).suffix(10))
        #expect(try files.item(at: ["DCIM", "x"]) == nil)
        #expect(try files.item(at: ["DCIM", "Camera", "Foto é.jpg", "x"]) == nil)
    }

    @Test func endsASessionLeftOpen() throws {
        let phone = FakePhone()
        phone.isOpen = true
        #expect(try open(phone).isUnlocked)
        #expect(phone.asked.prefix(3) == [0x1002, 0x1003, 0x1002])
    }

    @Test func isLockedWithoutStorage() throws {
        let phone = FakePhone()
        phone.storages = [:]
        #expect(try !open(phone).isUnlocked)
    }

    /// 500 bytes and the 12 in front fill a USB packet exactly.
    @Test(arguments: [0, 1, 500, 1 << 20, 2_500_000]) func writes(size: Int) throws {
        let phone = FakePhone()
        let folder = phone.add("Download", nil)
        let files = try open(phone)
        try files.write(file(bytes(size)), size: UInt64(size), to: ["Download", "a.bin"])
        #expect(phone.entries.values.first { $0.name == "a.bin" && $0.parent == folder }?.data == bytes(size))
        #expect(phone.emptyPackets >= (size == 500 ? 1 : 0))
        #expect(try files.item(at: ["Download", "a.bin"])?.size == UInt64(size))
    }

    @Test func replacesAFileOnlyOnceTheNewOneIsThere() throws {
        let phone = FakePhone()
        phone.add("a.txt", Data("old".utf8))
        let files = try open(phone)
        phone.refused = [0x100D]
        #expect(throws: PhoneError.self) { try files.write(file(Data("new".utf8)), size: 3, to: ["a.txt"]) }
        #expect(phone.names() == ["a.txt"])
        #expect(phone.entries.values.first?.data == Data("old".utf8))
        phone.refused = []
        try files.write(file(Data("new!".utf8)), size: 4, to: ["a.txt"])
        #expect(phone.names() == ["a.txt"])
        #expect(phone.entries.values.first?.data == Data("new!".utf8))
    }

    @Test func refusesWhatDoesNotFit() throws {
        let phone = FakePhone()
        phone.free = 2
        let files = try open(phone)
        #expect(throws: PhoneError.full) { try files.write(file(Data("new".utf8)), size: 3, to: ["a.txt"]) }
        #expect(phone.names().isEmpty)
    }

    @Test func movesRenamesAndDeletes() throws {
        let phone = FakePhone()
        phone.add("a.txt", Data("a".utf8))
        phone.add("b.txt", Data("b".utf8))
        let files = try open(phone)
        try files.makeFolder(["New"])
        #expect(throws: PhoneError.exists) { try files.makeFolder(["New"]) }
        #expect(throws: PhoneError.exists) { try files.move(["a.txt"], to: ["b.txt"]) }
        try files.move(["a.txt"], to: ["New", "c.txt"])
        #expect(try files.children(of: ["New"]).map(\.name) == ["c.txt"])
        #expect(try files.children(of: []).map(\.name).sorted() == ["New", "b.txt"])
        try files.delete(["New", "c.txt"])
        #expect(phone.names() == ["New", "b.txt"])
        #expect(throws: PhoneError.notFound) { try files.delete(["gone"]) }
        #expect(throws: PhoneError.notSupported) { try files.delete([]) }
        #expect(phone.names() == ["New", "b.txt"])
    }

    @Test func showsAFolderPerStorage() throws {
        let phone = FakePhone()
        phone.storages[0x20001] = "SD card"
        phone.add("a", nil)
        phone.add("b", nil, storage: 0x20001)
        let files = try open(phone)
        #expect(try files.children(of: []).map(\.name) == ["Internal storage", "SD card"])
        #expect(try files.children(of: ["SD card"]).map(\.name) == ["b"])
        #expect(throws: PhoneError.notSupported) { try files.delete(["SD card"]) }
        #expect(throws: PhoneError.notSupported) { try files.makeFolder(["x"]) }
        #expect(try files.space().total == 4 << 30)
    }

    @Test func noticesAnUnpluggedPhoneOnce() throws {
        let phone = FakePhone()
        let device = MTPDevice(phone)
        try device.open()
        let files = try PhoneFiles(device)
        var losses = 0
        device.onLost = { losses += 1 }
        phone.isUnplugged = true
        #expect(throws: PhoneError.lost) { try files.children(of: []) }
        #expect(throws: PhoneError.lost) { try files.children(of: []) }
        #expect(losses == 1)
    }

    @Test func findsTheEndpoints() {
        // Two interfaces; the second has the files.
        let bytes: [UInt8] = [9, 2, 0, 0, 2, 1, 0, 0, 0,
                              9, 4, 0, 0, 2, 255, 66, 1, 0, 7, 5, 0x81, 2, 0, 2, 0, 7, 5, 0x01, 2, 0, 2, 0,
                              9, 4, 1, 0, 3, 6, 1, 1, 0, 7, 5, 0x82, 2, 0, 4, 0, 7, 5, 0x02, 2, 0, 4, 0, 7, 5, 0x83, 3, 28, 0, 6]
        let ends = BulkEndpoints(bytes, interface: 1)
        #expect(ends?.input == 0x82 && ends?.output == 0x02 && ends?.packetSize == 1024)
        #expect(BulkEndpoints(Array(bytes.prefix(20)), interface: 1) == nil)
    }
}

@Suite struct DriveServerTests {
    private func serve(_ phone: FakePhone) throws -> DriveServer {
        let server = DriveServer(try open(phone), name: "Redmi: 8/Pro")
        // Not in the real Downloads.
        server.keptFiles.folders = []
        try server.start()
        return server
    }

    private func ask(_ server: DriveServer, _ method: String, _ path: String, _ headers: [String: String] = [:],
                     body: Data? = nil, password: String? = nil) async throws -> (code: Int, data: Data, headers: [AnyHashable: Any]) {
        var request = URLRequest(url: URL(string: "http://127.0.0.1:\(server.port)\(path)")!)
        request.httpMethod = method
        request.httpBody = body
        headers.forEach { request.setValue($1, forHTTPHeaderField: $0) }
        request.setValue("Basic " + Data("gubox:\(password ?? server.password)".utf8).base64EncodedString(), forHTTPHeaderField: "Authorization")
        let (data, response) = try await URLSession(configuration: .ephemeral).data(for: request)
        let answer = response as! HTTPURLResponse
        return (answer.statusCode, data, answer.allHeaderFields)
    }

    @Test func needsThePasswordAndTheName() async throws {
        let server = try serve(FakePhone())
        defer { server.stop() }
        #expect(server.name == "Redmi- 8-Pro")
        #expect(try await ask(server, "PROPFIND", "/Redmi-%208-Pro/").code == 207)
        #expect(try await ask(server, "PROPFIND", "/Redmi-%208-Pro/", password: "x").code == 401)
        #expect(try await ask(server, "PROPFIND", "/").code == 404)
        #expect(try await ask(server, "GET", "/Redmi-%208-Pro/%2E%2E/%2E%2E/etc/passwd").code == 404)
    }

    @Test func listsAndReads() async throws {
        let phone = FakePhone()
        phone.add("a & b <é>.txt", bytes(5_000_000), in: phone.add("Docs", nil))
        let server = try serve(phone), base = "/Redmi-%208-Pro/Docs/"
        defer { server.stop() }
        let list = String(decoding: try await ask(server, "PROPFIND", base, ["Depth": "1"]).data, as: UTF8.self)
        #expect(list.contains("a%20%26%20b%20%3C%C3%A9%3E.txt</D:href>") && list.contains("<D:getcontentlength>5000000<"))
        #expect(try XMLDocument(xmlString: list).rootElement()?.childCount == 2)
        let top = String(decoding: try await ask(server, "PROPFIND", base, ["Depth": "0"]).data, as: UTF8.self)
        #expect(top.contains("<D:collection/>") && !top.contains("quota"))
        let path = base + "a%20%26%20b%20%3C%C3%A9%3E.txt"
        #expect(try await ask(server, "GET", path).data == bytes(5_000_000))
        let part = try await ask(server, "GET", path, ["Range": "bytes=100-199"])
        #expect(part.code == 206 && part.data == bytes(5_000_000)[100..<200])
        #expect(try await ask(server, "GET", path, ["Range": "bytes=5000000-"]).code == 416)
        #expect(try await ask(server, "GET", base + "no").code == 404)
    }

    @Test func writesMovesAndKeepsMacFilesOffThePhone() async throws {
        let phone = FakePhone()
        let server = try serve(phone), base = "/Redmi-%208-Pro/", home = "http://127.0.0.1:\(server.port)/Redmi-%208-Pro/"
        defer { server.stop() }
        #expect(try await ask(server, "LOCK", base + "a.txt").headers["Lock-Token"] != nil)
        #expect(try await ask(server, "PUT", base + "a.txt", body: Data("one".utf8)).code == 201)
        #expect(try await ask(server, "PUT", base + "._a.txt", body: Data("mac".utf8)).code == 201)
        #expect(try await ask(server, "PUT", base + ".DS_Store", body: Data("mac".utf8)).code == 201)
        #expect(try await ask(server, "GET", base + "._a.txt").data == Data("mac".utf8))
        #expect(try await ask(server, "PROPFIND", base + "._b.txt").code == 404)
        #expect(phone.names() == ["a.txt"])
        #expect(try await ask(server, "PUT", base + "b.txt", body: Data("two".utf8)).code == 201)
        #expect(try await ask(server, "MOVE", base + "b.txt", ["Destination": home + "a.txt", "Overwrite": "F"]).code == 412)
        phone.refused = [0x9804]
        #expect(try await ask(server, "MOVE", base + "b.txt", ["Destination": home + "a.txt"]).code == 403)
        #expect(phone.names() == ["a.txt", "b.txt"])
        phone.refused = []
        #expect(try await ask(server, "MOVE", base + "b.txt", ["Destination": home + "a.txt"]).code == 201)
        #expect(phone.names() == ["a.txt"])
        #expect(try await ask(server, "GET", base + "a.txt").data == Data("two".utf8))
        #expect(try await ask(server, "MKCOL", base + "New").code == 201)
        #expect(try await ask(server, "MKCOL", base + ".Trashes").code == 403)
        #expect(try await ask(server, "DELETE", base + "New").code == 204)
        #expect(phone.names() == ["a.txt"])
        phone.free = 1
        try await Task.sleep(for: .seconds(5.1))
        #expect(try await ask(server, "PUT", base + "c.txt", body: Data("three".utf8)).code == 507)
        #expect(phone.names() == ["a.txt"])
    }

    /// macOS would take what came so far for the whole file.
    @Test func neverEndsABrokenFileEarly() async throws {
        let phone = FakePhone()
        phone.add("a.bin", bytes(5_000_000))
        let server = try serve(phone)
        var breaks = 0
        server.onBroken = { breaks += 1 }
        phone.unplugsAfterReads = 2
        let answer = Task { try await ask(server, "GET", "/Redmi-%208-Pro/a.bin").code }
        try await Task.sleep(for: .seconds(1))
        #expect(breaks == 1)
        server.stop()
        await #expect(throws: URLError.self) { _ = try await answer.value }
    }

    @Test(arguments: [AndroidUnsent.Reason.full, .disconnected, .refused]) func keepsAFileThatDidNotArrive(reason: AndroidUnsent.Reason) async throws {
        let phone = FakePhone()
        let server = try serve(phone)
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { server.stop(); try? FileManager.default.removeItem(at: home) }
        // The first one can't be made: there is a file in the way.
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        try Data().write(to: home.appendingPathComponent("closed"))
        let folder = home.appendingPathComponent("Kept")
        server.keptFiles.folders = [home.appendingPathComponent("closed/Kept"), folder]
        var told: [(name: String, reason: AndroidUnsent.Reason, folder: String?)] = []
        server.onUnsent = { told.append(($0, $1, $2)) }
        #expect(try await ask(server, "PUT", "/Redmi-%208-Pro/a.bin", body: Data()).code == 201)
        switch reason {
        case .full: phone.free = 10
        case .disconnected: phone.isUnplugged = true
        case .refused: phone.refused = [0x100D]
        }
        for _ in 0..<2 { #expect(try await ask(server, "PUT", "/Redmi-%208-Pro/a.bin", body: bytes(300_000)).code >= 400) }
        #expect(told.map(\.name) == ["a.bin", "a.bin"] && told.allSatisfy { $0.reason == reason && $0.folder == folder.path })
        for name in ["a.bin", "a 2.bin"] { #expect(try Data(contentsOf: folder.appendingPathComponent(name)) == bytes(300_000)) }
        // Not an empty file that looks like the real one.
        if reason != .disconnected { #expect(phone.names().isEmpty) }
    }

    @Test func readsRanges() {
        #expect(DriveServer.range("bytes=0-9", of: 100) == 0..<10)
        #expect(DriveServer.range("bytes=90-", of: 100) == 90..<100)
        #expect(DriveServer.range("bytes=-5", of: 100) == 95..<100)
        #expect(DriveServer.range("bytes=5-900", of: 100) == 5..<100)
        #expect(DriveServer.range("bytes=9-5", of: 100) == nil)
        #expect(DriveServer.range("lines=0-9", of: 100) == nil)
    }
}

import CryptoKit
import Foundation
import Testing
import GuBoxKit
@testable import GuBoxPhone

private let pair = Data(repeating: 7, count: 32), session = Data(repeating: 9, count: 16)

private func folder() throws -> URL {
    let place = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
    return place
}

private func names(_ folder: URL) throws -> [String] { try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted() }

/// A file as the phone sends it.
private func row(_ name: String, kind: String? = nil, _ parts: Data...) -> Data {
    var all = Data()
    let told = try! JSONEncoder().encode(["name": name, "kind": kind].compactMapValues { $0 })
    for part in [told] + parts + [Data()] {
        all.add(big: UInt32(part.count))
        all.append(part)
    }
    return all
}

private let end = Data(count: 4)

struct LinkPacketTests {
    // Made by the phone's Packet.java with the same keys.
    @Test func readsWhatThePhoneMakes() throws {
        let hello = try #require(LinkMeeting.bytes("01090909090909090909090909090909090000000000000005f4c0f9da12831c28afc1acfb2461e5c86a332e557e").flatMap(LinkPacket.init))
        #expect(hello.kind == .hello && hello.session == session && hello.number == 5)
        #expect(hello.body(LinkKeys.greeting(pair, session: session)) == Data("Phone".utf8))
        #expect(hello.body(LinkKeys.greeting(Data(repeating: 8, count: 32), session: session)) == nil)

        let data = try #require(LinkMeeting.bytes("040909090909090909090909090909090900000000000000065a0daab6bfd1e94924c565acb5ade168244bc8d2").flatMap(LinkPacket.init))
        #expect(data.body(LinkKeys.data(pair, session: session, macPart: Data(count: 16))) == Data("data".utf8))
        #expect(LinkKeys.room(pair) == "62498861928f9a000863c9a560e35ac7767f88ce08eae8646956fe7d5410811b")
    }

    @Test func refusesAChangedPacket() throws {
        let key = LinkKeys.greeting(pair, session: session)
        let whole = LinkPacket.make(.knock, session: session, number: 1, body: Data("x".utf8), key: key)
        #expect(LinkPacket(whole)?.body(key) == Data("x".utf8))
        for place in [0, 3, 20, whole.count - 1] {
            var changed = whole
            changed[place] ^= 1
            #expect(LinkPacket(changed)?.body(key) == nil)
        }
        #expect(LinkPacket(whole.prefix(30)) == nil)
    }

    @Test func meetingWordsAreSealed() throws {
        let key = LinkKeys.meeting(pair)
        let text = try #require(LinkMeeting.seal(.init(s: "09", a: ["1.2.3.4:5"]), key))
        #expect(LinkMeeting.open(text, key)?.a == ["1.2.3.4:5"])
        #expect(LinkMeeting.open(text, LinkKeys.meeting(Data(count: 32))) == nil)
    }

    @Test func readsAStunAnswer() {
        // 192.0.2.1:32853, from RFC 5769.
        let answer = Data([1, 1, 0, 12, 0x21, 0x12, 0xA4, 0x42] + [UInt8](repeating: 0, count: 12) + [0, 0x20, 0, 8, 0, 1, 0xA1, 0x47, 0xE1, 0x12, 0xA6, 0x43])
        #expect(LinkReceiver.stunAnswer(answer) == "192.0.2.1:32853")
        #expect(LinkReceiver.stunAnswer(answer.prefix(28)) == nil)
    }
}

struct IncomingFilesTests {
    @Test func savesFilesHoweverTheyAreCut() throws {
        let place = try folder()
        defer { try? FileManager.default.removeItem(at: place) }
        let all = row("a.txt", Data("one".utf8), Data("two".utf8)) + row("empty") + row("a.txt", Data("again".utf8)) + end
        for size in [1, 3, 7, all.count] {
            let files = IncomingFiles(folder: place)
            for start in stride(from: 0, to: all.count, by: size) { try files.take(all[start..<min(start + size, all.count)]) }
            #expect(files.isDone && files.saved.count == 3)
            #expect(try Data(contentsOf: files.saved[0]) == Data("onetwo".utf8))
            #expect(try Data(contentsOf: files.saved[2]) == Data("again".utf8))
        }
        #expect(try names(place).prefix(3) == ["a 2.txt", "a 3.txt", "a 4.txt"])
        #expect(try names(place).count == 12)
    }

    @Test func textBecomesNoFile() throws {
        let place = try folder()
        defer { try? FileManager.default.removeItem(at: place) }
        let files = IncomingFiles(folder: place)
        try files.take(row("Text", kind: "text", Data("Halo 😀".utf8), Data("\nMac".utf8)) + end)
        #expect(files.isDone && files.finished == 1 && files.saved.isEmpty)
        #expect(files.text == "Halo 😀\nMac")
        #expect(try names(place).isEmpty)

        let large = Data(count: 1 << 20)
        #expect(throws: IncomingFiles.Failure.garbled) { try IncomingFiles(folder: place).take(row("Text", kind: "text", large, large, large)) }
    }

    @Test func theScreenComesPieceByPiece() throws {
        let place = try folder()
        defer { try? FileManager.default.removeItem(at: place) }
        var all: [LinkScreen] = []
        var files: IncomingFiles? = IncomingFiles(folder: place)
        files?.screen = { all.append($0) }
        let bytes = row("Phone", kind: "screen", Data([1, 7]), Data([3]) + Data(count: 3000), Data([0]), Data([9, 9]), Data([2, 5])) + end
        for start in stride(from: 0, to: bytes.count, by: 701) { try files?.take(Data(bytes[start..<min(start + 701, bytes.count)])) }
        let video: [LinkScreen] = [.began("Phone"), .setup(Data([7])), .picture(Data(count: 3000)), .nothing, .picture(Data([5]))]
        #expect(all == video + [.ended])
        #expect(files?.isDone == true)

        // The phone is gone.
        all = []
        files = IncomingFiles(folder: place)
        files?.screen = { all.append($0) }
        try files?.take(row("Phone", kind: "screen", Data([1, 7])).dropLast(4))
        files = nil
        #expect(all == [.began("Phone"), .setup(Data([7])), .ended])
        #expect(try names(place).isEmpty)
    }

    @Test func leavesNothingUnfinished() throws {
        let place = try folder()
        defer { try? FileManager.default.removeItem(at: place) }
        var files: IncomingFiles? = IncomingFiles(folder: place)
        try files?.take(row("a.txt", Data("one".utf8)).dropLast(4))
        #expect(try names(place).count == 1)
        files = nil
        #expect(try names(place).isEmpty)

        // After a crash. Other files stay.
        let left = [".gubox-\(UUID().uuidString)", ".gubox-notes", "b.txt"]
        for name in left { try Data().write(to: place.appendingPathComponent(name)) }
        IncomingFiles.tidy(place)
        #expect(try names(place) == [".gubox-notes", "b.txt"])
    }

    @Test func aNameCannotLeaveTheFolder() {
        #expect(IncomingFiles.safe("../../.zshrc") == "-..-.zshrc")
        #expect(IncomingFiles.safe(".hidden") == "hidden")
        #expect(IncomingFiles.safe("a/b:c\nd") == "a-b-c-d")
        #expect(IncomingFiles.safe("..") == "File")
        let long = IncomingFiles.safe(String(repeating: "é", count: 400) + ".jpeg")
        #expect(long.hasSuffix(".jpeg") && long.utf8.count <= 255)
    }

    @Test func refusesNonsense() throws {
        let place = try folder()
        defer { try? FileManager.default.removeItem(at: place) }
        #expect(throws: IncomingFiles.Failure.garbled) { try IncomingFiles(folder: place).take(Data(repeating: 255, count: 8)) }
        #expect(throws: IncomingFiles.Failure.noRoom) { try IncomingFiles(folder: place.appendingPathComponent("gone")).take(row("a")) }
    }
}

struct LinkReceiverTests {
    /// Says hello and returns the answer, if any.
    private func hello(to port: UInt16, key: Data) -> LinkPacket? {
        let socket = Darwin.socket(AF_INET, SOCK_DGRAM, 0)
        defer { close(socket) }
        var wait = timeval(tv_sec: 0, tv_usec: 500_000), peer = LinkReceiver.address("127.0.0.1:\(port)")!
        setsockopt(socket, SOL_SOCKET, SO_RCVTIMEO, &wait, socklen_t(MemoryLayout<timeval>.size))
        let packet = LinkPacket.make(.hello, session: session, number: 1, body: Data("Phone".utf8), key: LinkKeys.greeting(key, session: session))
        _ = packet.withUnsafeBytes { bytes in
            withUnsafePointer(to: &peer) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { sendto(socket, bytes.baseAddress, bytes.count, 0, $0, 16) } }
        }
        var buffer = [UInt8](repeating: 0, count: 2048)
        let count = recv(socket, &buffer, buffer.count, 0)
        return count > 0 ? LinkPacket(Data(buffer[..<count])) : nil
    }

    @Test func answersOnlyItsPhone() throws {
        let place = try folder()
        defer { try? FileManager.default.removeItem(at: place) }
        let receiver = try LinkReceiver(pair: pair, port: 0, folder: place, name: "Mac", events: .init())
        receiver.start()
        defer { receiver.stop() }
        #expect(hello(to: receiver.port, key: Data(repeating: 8, count: 32)) == nil)
        let welcome = try #require(hello(to: receiver.port, key: pair))
        #expect(welcome.kind == .welcome)
        #expect(welcome.body(LinkKeys.greeting(pair, session: session))?.dropFirst(16) == Data("Mac".utf8))
    }
}

struct LinkShelfTests {
    @Test func givesWhatIsOnItPieceByPiece() throws {
        let place = try folder()
        defer { try? FileManager.default.removeItem(at: place) }
        let outbox = AndroidOutbox(place: place.appendingPathComponent("Outbox")), file = place.appendingPathComponent("a.bin")
        let bytes = Data((0..<2500).map { UInt8($0 % 251) })
        try bytes.write(to: file)
        try outbox.add(file)
        try outbox.add(text: "Halo 😀")
        // The copy stays.
        try FileManager.default.removeItem(at: file)
        let items = outbox.items()
        #expect(items.map(\.name) == ["a.bin", "Text"] && items.map(\.isText) == [false, true] && items[0].size == 2500)
        #expect(try FileManager.default.attributesOfItem(atPath: outbox.content(items[0]).path)[.posixPermissions] as? Int == 0o600)

        let shelf = LinkShelf(items.map { .init(id: $0.id, name: $0.name, size: $0.size, isText: $0.isText, file: outbox.content($0)) }, revision: 7)
        #expect((0..<3).reduce(Data()) { $0 + (shelf.piece(UInt32($1), of: items[0].id) ?? Data()) } == bytes)
        #expect(shelf.piece(3, of: items[0].id) == nil && shelf.piece(.max, of: items[0].id) == nil)
        #expect(shelf.piece(0, of: items[1].id) == Data("Halo 😀".utf8))
        #expect(shelf.piece(0, of: 7) == shelf.list && shelf.piece(0, of: 6) == nil && shelf.piece(0, of: 99) == nil)

        outbox.remove(items[0].id)
        #expect(outbox.items().map(\.name) == ["Text"])
        #expect(throws: AndroidOutbox.Failure.folder) { try outbox.add(place) }
        #expect(throws: AndroidOutbox.Failure.empty) { try outbox.add(text: "") }
        outbox.removeAll()
        #expect(outbox.items().isEmpty)
    }
}

struct AndroidPairTests {
    @Test func onlyTheUserCanReadIt() throws {
        let place = try folder().appendingPathComponent("guBOX/phone.json")
        defer { AndroidPair.remove(at: place) }
        var pair = AndroidPair()
        try pair.save(to: place)
        pair.phone = "Phone"
        try pair.save(to: place)
        #expect(AndroidPair.load(from: place) == pair)
        #expect(try FileManager.default.attributesOfItem(atPath: place.path)[.posixPermissions] as? Int == 0o600)
        #expect(AndroidPair().key != pair.key)
    }

    @Test func theCodeSaysWhereTheMacIs() {
        var pair = AndroidPair()
        (pair.key, pair.port) = (Data(repeating: 7, count: 32), 50000)
        let key = String(repeating: "07", count: 32)
        #expect(pair.link(addresses: ["10.0.0.2", "192.168.1.5"], meeting: "") == "gubox://pair?k=\(key)&p=50000&a=10.0.0.2,192.168.1.5")
        #expect(pair.link(addresses: [], meeting: "https://x.test").hasSuffix("&a=&m=https://x.test"))
    }
}

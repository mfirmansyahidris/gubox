import CryptoKit
import Foundation
import GuBoxKit

/// Waits for the phone's call when it is on another network. Phone and Mac leave each other
/// their addresses, encrypted, in a Firebase Realtime Database; the files never go there.
final class LinkMeeting: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    static let servers = ["stun.cloudflare.com:3478", "stun.l.google.com:19302"]

    struct Call: Codable {
        /// The session, in hex.
        var s: String
        var a: [String]
    }

    private let room: URL, key: SymmetricKey, receiver: LinkReceiver
    private let queue = OperationQueue()
    private lazy var session: URLSession = {
        let settings = URLSessionConfiguration.ephemeral
        // The database says something every 30 seconds.
        settings.timeoutIntervalForRequest = 80
        settings.timeoutIntervalForResource = .infinity
        settings.waitsForConnectivity = true
        return URLSession(configuration: settings, delegate: self, delegateQueue: queue)
    }()
    private var text = Data()
    private var pause: TimeInterval = 2
    private var isStopped = false
    private var answered: [String] = []

    init?(_ place: String, pair: Data, receiver: LinkReceiver) {
        guard let base = URL(string: place), base.host != nil else { return nil }
        room = base.appendingPathComponent("m").appendingPathComponent(LinkKeys.room(pair))
        key = LinkKeys.meeting(pair)
        self.receiver = receiver
        super.init()
        queue.maxConcurrentOperationCount = 1
    }

    func start() { queue.addOperation { self.listen() } }

    func stop() {
        queue.addOperation {
            self.isStopped = true
            self.session.invalidateAndCancel()
        }
    }

    private func listen() {
        guard !isStopped else { return }
        text = Data()
        var request = URLRequest(url: room.appendingPathComponent("call.json"))
        request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        session.dataTask(with: request).resume()
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard dataTask.originalRequest?.httpMethod == "GET" else { return }
        text.append(data)
        while let end = text.range(of: Data("\n".utf8)) {
            let line = String(decoding: text[..<end.lowerBound], as: UTF8.self)
            text = Data(text[end.upperBound...])
            if line.hasPrefix("data:") { take(line.dropFirst(5)) }
        }
        if text.count > 64 << 10 { dataTask.cancel() }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard task.originalRequest?.httpMethod == "GET", !isStopped else { return }
        DispatchQueue.global().asyncAfter(deadline: .now() + pause) { [weak self] in self?.start() }
        pause = min(pause * 2, 60)
    }

    private func take(_ line: Substring) {
        struct Event: Decodable { var data: String? }
        guard let sealed = (try? JSONDecoder().decode(Event.self, from: Data(line.utf8)))?.data else { return }
        pause = 2
        guard let call = Self.open(sealed, key), let id = Self.bytes(call.s), id.count == 16, !answered.contains(call.s) else { return }
        answered = (answered + [call.s]).suffix(20)
        receiver.knock(id, at: call.a)
        let own = receiver.publicAddresses(from: Self.servers) + AndroidPair.addresses().map { "\($0):\(receiver.port)" }
        var request = URLRequest(url: room.appendingPathComponent("answer.json"))
        request.httpMethod = "PUT"
        request.httpBody = Self.seal(Call(s: call.s, a: own), key).flatMap { try? JSONEncoder().encode($0) }
        session.dataTask(with: request).resume()
    }

    static func seal(_ call: Call, _ key: SymmetricKey) -> String? {
        (try? JSONEncoder().encode(call)).flatMap { try? AES.GCM.seal($0, using: key).combined }?.base64EncodedString()
    }

    static func open(_ text: String, _ key: SymmetricKey) -> Call? {
        Data(base64Encoded: text).flatMap { try? AES.GCM.SealedBox(combined: $0) }.flatMap { try? AES.GCM.open($0, using: key) }
            .flatMap { try? JSONDecoder().decode(Call.self, from: $0) }
    }

    static func bytes(_ hex: String) -> Data? {
        let digits = Array(hex.utf8)
        guard digits.count % 2 == 0 else { return nil }
        let bytes = stride(from: 0, to: digits.count, by: 2).compactMap { UInt8(String(decoding: digits[$0...$0 + 1], as: UTF8.self), radix: 16) }
        return bytes.count * 2 == digits.count ? Data(bytes) : nil
    }
}

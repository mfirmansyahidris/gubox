import Foundation

/// The phone whose app, guBOX Connect, may reach this Mac. Made by the dashboard, used by the
/// Android helper. In a file only the user can read, as the key in it is all it takes.
public struct AndroidPair: Codable, Equatable, Sendable {
    public var key: Data
    /// Stays the same, so that the phone finds this Mac on the same network.
    public var port: UInt16
    /// The phone's name, once it scanned the code.
    public var phone: String?
    /// Off: the phone stays paired and can take what is sent to it, but this Mac takes nothing.
    public var takesFiles = true

    public init() {
        var random = SystemRandomNumberGenerator()
        key = Data((0..<32).map { _ in UInt8.random(in: 0...255, using: &random) })
        port = UInt16.random(in: 49_200...65_000, using: &random)
    }

    /// Where phone and Mac leave their addresses for each other when they are on different
    /// networks: a Firebase Realtime Database with the rules in Android/meeting-rules.json. Empty: only on the same network.
    /// Scripts/bundle-app.sh puts it in from Support/meeting-url, which is not in Git.
    public static let meeting = Bundle.main.object(forInfoDictionaryKey: "GuBoxMeeting") as? String ?? ""

    /// What the QR code says.
    public func link(addresses: [String], meeting: String = AndroidPair.meeting) -> String {
        var parts = URLComponents()
        parts.scheme = "gubox"
        parts.host = "pair"
        parts.queryItems = [
            URLQueryItem(name: "k", value: key.map { String(format: "%02x", $0) }.joined()),
            URLQueryItem(name: "p", value: String(port)),
            URLQueryItem(name: "a", value: addresses.joined(separator: ","))
        ]
        if !meeting.isEmpty { parts.queryItems?.append(URLQueryItem(name: "m", value: meeting)) }
        return parts.string ?? ""
    }

    // MARK: - Its file

    public static let place = URL.applicationSupportDirectory.appending(path: "guBOX/phone.json")

    public static func load(from place: URL = place) -> AndroidPair? {
        (try? Data(contentsOf: place)).flatMap { try? JSONDecoder().decode(AndroidPair.self, from: $0) }
    }

    public func save(to place: URL = place) throws {
        let files = FileManager.default
        try files.createDirectory(at: place.deletingLastPathComponent(), withIntermediateDirectories: true)
        // Closed to others before the key is in it.
        let new = place.appendingPathExtension("new")
        try? files.removeItem(at: new)
        guard files.createFile(atPath: new.path, contents: try JSONEncoder().encode(self), attributes: [.posixPermissions: 0o600]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        _ = try files.replaceItemAt(place, withItemAt: new)
    }

    public static func remove(at place: URL = place) { try? FileManager.default.removeItem(at: place) }

    /// This Mac's own addresses on its networks.
    public static func addresses() -> [String] {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0 else { return [] }
        defer { freeifaddrs(list) }
        var found: [String] = []
        for item in sequence(first: list, next: { $0?.pointee.ifa_next }) {
            guard let item = item?.pointee, let address = item.ifa_addr, address.pointee.sa_family == UInt8(AF_INET),
                  item.ifa_flags & UInt32(IFF_UP) != 0, item.ifa_flags & UInt32(IFF_LOOPBACK | IFF_POINTOPOINT) == 0 else { continue }
            var name = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(address, socklen_t(address.pointee.sa_len), &name, socklen_t(name.count), nil, 0, NI_NUMERICHOST) == 0 else { continue }
            let text = String(decoding: name.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), as: UTF8.self)
            if !text.hasPrefix("169.254.") { found.append(text) }
        }
        return found
    }
}

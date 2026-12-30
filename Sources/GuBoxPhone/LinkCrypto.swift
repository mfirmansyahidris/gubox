import CryptoKit
import Foundation

/// One packet between the phone's guBOX app and this Mac:
/// kind (1 byte), session (16), number (8), then the encrypted body with its tag (16).
/// `Android/src/io/github/mfirmansyahidris/gubox/Packet.java` is its other half.
struct LinkPacket {
    enum Kind: UInt8 {
        /// The phone asks for a session. Repeated until there is a welcome.
        case hello = 1
        /// The Mac opens the way through a router for the phone's hello.
        case knock = 2
        /// The Mac's part of the session's key.
        case welcome = 3
        case data = 4
        case ack = 5
        /// The phone asks for something from the shelf.
        case ask = 6
        /// The answer.
        case piece = 7
    }

    static let headerSize = 25
    static let tagSize = 16

    let kind: Kind
    let session: Data
    let number: UInt64
    private let header: Data
    private let sealed: Data

    /// Nil for anything that can't be one.
    init?(_ bytes: Data) {
        guard bytes.count >= Self.headerSize + Self.tagSize, let kind = Kind(rawValue: bytes[bytes.startIndex]) else { return nil }
        self.kind = kind
        header = Data(bytes.prefix(Self.headerSize))
        session = Data(header[1..<17])
        number = header[17..<25].reduce(0) { $0 << 8 | UInt64($1) }
        sealed = Data(bytes.dropFirst(Self.headerSize))
    }

    func body(_ key: SymmetricKey) -> Data? {
        guard let box = try? AES.GCM.SealedBox(nonce: Self.nonce(kind, number), ciphertext: sealed.dropLast(Self.tagSize),
                                               tag: sealed.suffix(Self.tagSize)) else { return nil }
        return try? AES.GCM.open(box, using: key, authenticating: header)
    }

    static func make(_ kind: Kind, session: Data, number: UInt64, body: Data, key: SymmetricKey) -> Data {
        var header = Data([kind.rawValue]) + session
        header.add(big: number)
        // Fails only with a nonce of the wrong size.
        let box = try! AES.GCM.seal(body, using: key, nonce: nonce(kind, number), authenticating: header)
        return header + box.ciphertext + box.tag
    }

    private static func nonce(_ kind: Kind, _ number: UInt64) -> AES.GCM.Nonce {
        var bytes = Data([0, 0, 0, kind.rawValue])
        bytes.add(big: number)
        return try! AES.GCM.Nonce(data: bytes)
    }
}

/// Every key comes from the one in the QR code.
enum LinkKeys {
    /// Hello, knock and welcome of one session.
    static func greeting(_ pair: Data, session: Data) -> SymmetricKey { key(pair, salt: session, "guBOX greeting") }

    /// What follows. The Mac's part is new each time, so a recorded session is worthless.
    static func data(_ pair: Data, session: Data, macPart: Data) -> SymmetricKey { key(pair, salt: session + macPart, "guBOX data") }

    /// For the addresses that phone and Mac leave for each other.
    static func meeting(_ pair: Data) -> SymmetricKey { key(pair, salt: Data(), "guBOX meeting") }

    /// Where they leave them. Can't be guessed, and says nothing about the key.
    static func room(_ pair: Data) -> String {
        key(pair, salt: Data(), "guBOX room").withUnsafeBytes { $0.map { String(format: "%02x", $0) }.joined() }
    }

    private static func key(_ pair: Data, salt: Data, _ use: String) -> SymmetricKey {
        HKDF<SHA256>.deriveKey(inputKeyMaterial: SymmetricKey(data: pair), salt: salt, info: Data(use.utf8), outputByteCount: 32)
    }

    static func random(_ count: Int) -> Data {
        SymmetricKey(size: .init(bitCount: count * 8)).withUnsafeBytes { Data($0) }
    }
}

extension Data {
    mutating func add<T: FixedWidthInteger>(big value: T) { Swift.withUnsafeBytes(of: value.bigEndian) { append(contentsOf: $0) } }

    /// Read from `offset` on. The caller checked the size.
    func big<T: FixedWidthInteger>(at offset: Int) -> T {
        self[(startIndex + offset)..<(startIndex + offset + MemoryLayout<T>.size)].reduce(0) { $0 << 8 | T($1) }
    }
}

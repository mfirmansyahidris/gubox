/// Reads the domain a program asks for from the first bytes of its HTTPS connection.
/// That name is sent before encryption starts.
struct TLSHello {
    private(set) var domain: String?
    /// True once there is nothing more to wait for, with or without a domain.
    private(set) var isDone = false
    private var bytes: [UInt8] = []

    mutating func feed(_ data: UnsafeRawBufferPointer) {
        guard !isDone else { return }
        bytes += data
        // The greeting may come in several records and several pieces.
        var greeting: [UInt8] = [], place = 0
        while place + 5 <= bytes.count {
            guard bytes[place] == 0x16 else {
                // Other data may follow the greeting at once.
                if greeting.isEmpty { return finish(nil) }
                break
            }
            let end = place + 5 + (Int(bytes[place + 3]) << 8 | Int(bytes[place + 4]))
            greeting += bytes[(place + 5)..<min(end, bytes.count)]
            place = end
        }
        guard greeting.count >= 4 else { return giveUpIfLong() }
        guard greeting[0] == 1 else { return finish(nil) }
        let length = 4 + (Int(greeting[1]) << 16 | Int(greeting[2]) << 8 | Int(greeting[3]))
        guard greeting.count >= length else { return giveUpIfLong() }
        finish(Self.domain(in: greeting[..<length]))
    }

    private mutating func giveUpIfLong() { if bytes.count > 65_536 { finish(nil) } }

    private mutating func finish(_ name: String?) {
        domain = name
        isDone = true
        bytes = []
    }

    private static func domain(in greeting: ArraySlice<UInt8>) -> String? {
        var place = 38   // after the type, length, version and random bytes
        func number(_ size: Int) -> Int? {
            guard place + size <= greeting.count else { return nil }
            defer { place += size }
            return greeting[place..<(place + size)].reduce(0) { $0 << 8 | Int($1) }
        }
        for size in [1, 2, 1] {   // session, ciphers, compression
            guard let length = number(size) else { return nil }
            place += length
        }
        guard number(2) != nil else { return nil }
        while let kind = number(2), let length = number(2) {
            guard kind == 0 else { place += length; continue }
            guard number(3) != nil, let size = number(2), size > 0, place + size <= greeting.count else { return nil }
            let name = greeting[place..<(place + size)]
            return name.allSatisfy { $0 > 32 && $0 < 127 } ? String(decoding: name, as: UTF8.self) : nil
        }
        return nil
    }
}

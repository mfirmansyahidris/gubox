import Darwin
import Foundation

/// The Mac's list of open TCP connections (IPv4), read once. The system gives it to any
/// program, also for connections that belong to other users.
struct ConnectionTable {
    struct Peer: Hashable { let address: UInt32, port: UInt16 }   // in network byte order, host byte order
    struct Owner { let pid: pid_t, address: UInt32, port: UInt16 }

    private var owners: [Peer: Owner] = [:]

    /// Who opened the connection from this address and port, and where it was meant to go.
    subscript(peer: Peer) -> Owner? { owners[peer] }

    /// Keeps only connections to `port`.
    static func current(to port: UInt16) -> ConnectionTable {
        let name = "net.inet.tcp.pcblist_n"
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0 else { return ConnectionTable() }
        size += 16_384   // connections opened in between
        var bytes = [UInt8](repeating: 0, count: size)
        guard sysctlbyname(name, &bytes, &size, nil, 0) == 0 else { return ConnectionTable() }
        return ConnectionTable(bytes: bytes.prefix(size), to: port)
    }

    private init() {}

    /// The list is a row of records, each with its length and kind first. A connection's
    /// addresses come in one record (0x10), its program in a later one (0x01).
    init(bytes: ArraySlice<UInt8>, to port: UInt16) {
        bytes.withUnsafeBytes { data in
            func number<T: FixedWidthInteger>(_ place: Int, _: T.Type) -> T { data.loadUnaligned(fromByteOffset: place, as: T.self) }
            guard data.count >= 24 else { return }
            var place = (Int(number(0, UInt32.self)) + 7) & ~7
            var found: (Peer, address: UInt32, port: UInt16)?
            while place + 8 <= data.count {
                let length = Int(number(place, UInt32.self)), kind = number(place + 4, UInt32.self)
                guard length > 24, place + length <= data.count else { break }
                if kind == 0x10, length >= 80 {
                    let target = number(place + 16, UInt16.self).byteSwapped
                    let isIPv4 = data[place + 44] & 1 != 0
                    found = isIPv4 && target == port
                        ? (Peer(address: number(place + 76, UInt32.self), port: number(place + 18, UInt16.self).byteSwapped), number(place + 60, UInt32.self), target)
                        : nil
                } else if kind == 0x01, length >= 76, let connection = found {
                    let acting = number(place + 72, Int32.self), last = number(place + 68, Int32.self)
                    owners[connection.0] = Owner(pid: acting > 0 ? acting : last, address: connection.address, port: connection.port)
                    found = nil
                }
                place += (length + 7) & ~7
            }
        }
    }
}

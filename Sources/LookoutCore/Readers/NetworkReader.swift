import Darwin

/// Reads network throughput from the kernel's 64-bit interface counters.
/// Loopback, VPN tunnels and Apple peer-to-peer links are skipped so traffic
/// is not counted twice.
public final class NetworkReader {
    private static let ignoredPrefixes = ["lo", "utun", "awdl", "llw", "gif", "stf", "anpi", "ipsec"]

    private var previous: (counters: ByteCounters, at: ContinuousClock.Instant)?

    public init() {}

    public func read() -> NetworkThroughput? {
        guard let counters = Self.readCounters() else { return nil }
        let now = ContinuousClock.now
        defer { previous = (counters, now) }

        guard let previous else {
            return NetworkThroughput(
                downloadPerSecond: 0,
                uploadPerSecond: 0,
                totalDownloaded: counters.received,
                totalUploaded: counters.sent
            )
        }

        let seconds = RateCalculator.seconds(now - previous.at)
        return NetworkThroughput(
            downloadPerSecond: RateCalculator.rate(
                from: previous.counters.received, to: counters.received, seconds: seconds
            ),
            uploadPerSecond: RateCalculator.rate(
                from: previous.counters.sent, to: counters.sent, seconds: seconds
            ),
            totalDownloaded: counters.received,
            totalUploaded: counters.sent
        )
    }

    static func readCounters() -> ByteCounters? {
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
        var length = 0
        guard sysctl(&mib, u_int(mib.count), nil, &length, nil, 0) == 0, length > 0 else {
            return nil
        }
        var buffer = [UInt8](repeating: 0, count: length)
        guard sysctl(&mib, u_int(mib.count), &buffer, &length, nil, 0) == 0 else { return nil }

        var received: UInt64 = 0
        var sent: UInt64 = 0

        buffer.withUnsafeBytes { raw in
            var offset = 0
            while offset + MemoryLayout<if_msghdr>.size <= length {
                let header = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr.self)
                defer { offset += Int(header.ifm_msglen) }
                guard header.ifm_msglen > 0 else { break }
                guard Int32(header.ifm_type) == RTM_IFINFO2,
                      offset + MemoryLayout<if_msghdr2>.size <= length else { continue }

                let message = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr2.self)
                guard message.ifm_flags & IFF_LOOPBACK == 0,
                      !isIgnored(interfaceIndex: message.ifm_index) else { continue }

                received += message.ifm_data.ifi_ibytes
                sent += message.ifm_data.ifi_obytes
            }
        }
        return ByteCounters(received: received, sent: sent)
    }

    private static func isIgnored(interfaceIndex: UInt16) -> Bool {
        var name = [CChar](repeating: 0, count: Int(IF_NAMESIZE))
        guard if_indextoname(UInt32(interfaceIndex), &name) != nil else { return false }
        let interface = String(decoding: name.prefix { $0 != 0 }.map(UInt8.init), as: UTF8.self)
        return ignoredPrefixes.contains { interface.hasPrefix($0) }
    }
}

extension NetworkReader {
    /// Link speed of an interface in bytes per second (Wi-Fi: the current transmit rate),
    /// or nil when the system does not report one.
    public static func linkSpeed(interface name: String) -> Double? {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0 else { return nil }
        defer { freeifaddrs(list) }
        var entry = list
        while let current = entry {
            defer { entry = current.pointee.ifa_next }
            guard let address = current.pointee.ifa_addr, address.pointee.sa_family == UInt8(AF_LINK),
                  let data = current.pointee.ifa_data,
                  String(cString: current.pointee.ifa_name) == name else { continue }
            let bits = data.assumingMemoryBound(to: if_data.self).pointee.ifi_baudrate
            return bits > 0 ? Double(bits) / 8 : nil
        }
        return nil
    }
}

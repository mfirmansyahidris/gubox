/// What the SSD reports about itself (the NVMe health log).
public struct SSDHealth: Sendable, Equatable {
    /// Share of the rated life used, in percent. Can pass 100: the rating is an estimate.
    public var percentUsed: Int
    /// Spare blocks left, in percent.
    public var sparePercent: Int
    public var temperature: Int
    public var bytesRead: UInt64
    public var bytesWritten: UInt64
    public var mediaErrors: UInt64

    public var healthFraction: Double { Double(max(0, 100 - percentUsed)) / 100 }

    /// Reads the 512-byte log: little-endian counters, data in units of 512,000 bytes,
    /// temperature in kelvin.
    init?(log: [UInt8]) {
        guard log.count >= 512 else { return nil }
        /// The counters are 16 bytes long; the low 8 hold any real value.
        func counter(_ offset: Int) -> UInt64 {
            (0..<8).reduce(0) { $0 | UInt64(log[offset + $1]) << (8 * UInt64($1)) }
        }
        temperature = Int(log[1]) + Int(log[2]) << 8 - 273
        sparePercent = Int(log[3])
        percentUsed = Int(log[5])
        bytesRead = counter(32).multipliedReportingOverflow(by: 512_000).partialValue
        bytesWritten = counter(48).multipliedReportingOverflow(by: 512_000).partialValue
        mediaErrors = counter(160)
    }
}

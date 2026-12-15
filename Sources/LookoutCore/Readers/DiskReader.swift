import Foundation
import IOKit

/// Reads startup volume capacity and read/write throughput of all block storage drivers.
/// Capacity changes slowly, so it is refreshed only every few samples.
public final class DiskReader {
    private let volumeURL: URL
    private let capacityRefreshEvery: Int
    private var samplesSinceCapacityRefresh: Int
    private var capacity: (total: UInt64, available: UInt64) = (0, 0)
    private var previous: (counters: ByteCounters, at: ContinuousClock.Instant)?

    public init(volumeURL: URL = URL(fileURLWithPath: "/"), capacityRefreshEvery: Int = 10) {
        self.volumeURL = volumeURL
        self.capacityRefreshEvery = max(1, capacityRefreshEvery)
        // Start "due" so the very first read fetches capacity.
        self.samplesSinceCapacityRefresh = self.capacityRefreshEvery
    }

    public func read() -> DiskUsage? {
        refreshCapacityIfNeeded()

        let now = ContinuousClock.now
        var readRate = 0.0
        var writeRate = 0.0
        if let counters = Self.readIOCounters() {
            if let previous {
                let seconds = RateCalculator.seconds(now - previous.at)
                // `received` holds bytes read, `sent` holds bytes written.
                readRate = RateCalculator.rate(
                    from: previous.counters.received, to: counters.received, seconds: seconds
                )
                writeRate = RateCalculator.rate(
                    from: previous.counters.sent, to: counters.sent, seconds: seconds
                )
            }
            previous = (counters, now)
        }

        guard capacity.total > 0 else { return nil }
        return DiskUsage(
            totalCapacity: capacity.total,
            availableCapacity: capacity.available,
            readPerSecond: readRate,
            writePerSecond: writeRate
        )
    }

    private func refreshCapacityIfNeeded() {
        guard samplesSinceCapacityRefresh >= capacityRefreshEvery else {
            samplesSinceCapacityRefresh += 1
            return
        }
        samplesSinceCapacityRefresh = 0

        let keys: Set<URLResourceKey> = [
            .volumeTotalCapacityKey,
            .volumeAvailableCapacityForImportantUsageKey
        ]
        guard let values = try? volumeURL.resourceValues(forKeys: keys),
              let total = values.volumeTotalCapacity else { return }
        let available = values.volumeAvailableCapacityForImportantUsage ?? 0
        capacity = (UInt64(max(0, total)), UInt64(max(0, available)))
    }

    static func readIOCounters() -> ByteCounters? {
        var iterator: io_iterator_t = 0
        let matching = IOServiceMatching("IOBlockStorageDriver")
        guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS else {
            return nil
        }
        defer { IOObjectRelease(iterator) }

        var bytesRead: UInt64 = 0
        var bytesWritten: UInt64 = 0
        var service = IOIteratorNext(iterator)
        while service != 0 {
            if let property = IORegistryEntryCreateCFProperty(
                service, "Statistics" as CFString, kCFAllocatorDefault, 0
            )?.takeRetainedValue() as? [String: Any] {
                bytesRead += (property["Bytes (Read)"] as? NSNumber)?.uint64Value ?? 0
                bytesWritten += (property["Bytes (Write)"] as? NSNumber)?.uint64Value ?? 0
            }
            IOObjectRelease(service)
            service = IOIteratorNext(iterator)
        }
        return ByteCounters(received: bytesRead, sent: bytesWritten)
    }
}

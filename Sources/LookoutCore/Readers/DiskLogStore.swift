import Darwin
import Foundation

/// Keeps the `DiskLog` in Application Support. The menu bar helper adds to it while it
/// runs, and the dashboard while its System page shows; a lock keeps them apart.
public enum DiskLogStore {
    private static var folder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Lookout", isDirectory: true)
    }

    /// Adds the counters as they are now, and returns the log with them.
    @discardableResult
    public static func record(health: SSDHealth? = SSDHealthReader.read()) -> DiskLog? {
        guard let health, let boot = Sysctl.string("kern.bootsessionuuid"), let swap = swapWritten() else { return nil }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let lock = open(folder.appendingPathComponent("disk-log.lock").path, O_CREAT | O_RDWR | O_EXLOCK, 0o600)
        defer { if lock >= 0 { close(lock) } }

        let file = folder.appendingPathComponent("disk-log.json")
        var log = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(DiskLog.self, from: $0) } ?? DiskLog()
        // The first time: the average since the Mac started, rather than an empty graph.
        if log.last == nil, let started = bootDate(), let written = DiskReader.readIOCounters()?.sent {
            log.add(DiskWriteSample(date: started, written: health.bytesWritten - min(written, health.bytesWritten), swap: 0, boot: boot))
        }
        log.add(DiskWriteSample(date: Date(), written: health.bytesWritten, swap: swap, boot: boot))
        try? JSONEncoder().encode(log).write(to: file, options: .atomic)
        return log
    }

    private static func bootDate() -> Date? {
        var time = timeval()
        var size = MemoryLayout<timeval>.size
        guard sysctlbyname("kern.boottime", &time, &size, nil, 0) == 0, time.tv_sec > 0 else { return nil }
        return Date(timeIntervalSince1970: TimeInterval(time.tv_sec))
    }

    /// Bytes written to swap since the Mac started.
    private static func swapWritten() -> UInt64? {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        let result = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics64(host, HOST_VM_INFO64, $0, &count) }
        }
        return result == KERN_SUCCESS ? stats.swapouts * UInt64(getpagesize()) : nil
    }
}

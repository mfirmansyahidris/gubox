import Darwin
import Foundation

/// How much one app, all its processes together, has read and written.
public struct AppDiskUse: Sendable, Equatable, Identifiable {
    public var name: String
    public var bytesRead: UInt64
    public var bytesWritten: UInt64
    public var id: String { name }
}

/// Adds up disk use per app, since each of its processes started. macOS tells it only
/// for the user's own processes, so its own background services are mostly missing.
public enum AppDiskReader {
    public static func read() -> [AppDiskUse] {
        var pids = [pid_t](repeating: 0, count: Int(proc_listallpids(nil, 0)) + 64)
        let count = Int(proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size)))
        var apps: [String: AppDiskUse] = [:]
        for pid in pids.prefix(max(0, count)) where pid > 0 {
            var usage = rusage_info_v4()
            let result = withUnsafeMutablePointer(to: &usage) {
                $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V4, $0) }
            }
            guard result == 0, usage.ri_diskio_bytesread + usage.ri_diskio_byteswritten > 0, let name = name(of: pid) else { continue }
            apps[name, default: AppDiskUse(name: name, bytesRead: 0, bytesWritten: 0)].bytesRead += usage.ri_diskio_bytesread
            apps[name]?.bytesWritten += usage.ri_diskio_byteswritten
        }
        return Array(apps.values)
    }

    private static func name(of pid: pid_t) -> String? {
        var buffer = [UInt8](repeating: 0, count: 4096)
        guard proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else { return nil }
        return appName(path: String(decoding: buffer.prefix { $0 != 0 }, as: UTF8.self))
    }

    /// The outermost app a program is inside, so helpers count as their app; else the
    /// program's own name.
    static func appName(path: String) -> String {
        let parts = path.split(separator: "/")
        if let app = parts.first(where: { $0.hasSuffix(".app") }) { return String(app.dropLast(4)) }
        return parts.last.map(String.init) ?? path
    }
}

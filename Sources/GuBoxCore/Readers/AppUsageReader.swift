import Darwin
import Foundation

/// What one app, all its processes together, is using.
public struct AppUsage: Sendable, Equatable, Identifiable {
    public var name: String
    /// Share of all cores, 0...1.
    public var cpu: Double = 0
    public var memory: UInt64 = 0
    /// Received and sent, bytes per second.
    public var network: Double = 0
    /// Bytes written since each of its processes started.
    public var written: UInt64 = 0
    /// Power its work on the processor takes.
    public var watts: Double = 0
    public var id: String { name }
}

/// Adds up use per app. CPU, power and network are averages since the read before, so the
/// first read only starts the count and returns nil.
///
/// macOS tells a process's memory, disk use and power only to the user who runs it; for the
/// services macOS runs itself, `ps` still gives the CPU time and `nettop` the traffic. One
/// read costs about 40 ms of CPU time, most of it in those two tools.
public actor AppUsageReader {
    private struct Counters {
        /// When CPU time and energy were read; nil if they could not be.
        var time: ContinuousClock.Instant?
        var cpuSeconds = 0.0
        var energy: UInt64 = 0
        var network: UInt64 = 0
    }

    /// `networkTime`: when the traffic was read. The two tools take from 30 to 400 ms, so one
    /// time for all would make a busy app's share of the CPU far too high or too low.
    private var last: (networkTime: ContinuousClock.Instant, counters: [pid_t: Counters])?
    private let ticksToSeconds: Double = {
        var base = mach_timebase_info_data_t()
        mach_timebase_info(&base)
        return Double(base.numer) / Double(base.denom) / 1e9
    }()

    public init() {}

    public func read() -> [AppUsage]? {
        var counters: [pid_t: Counters] = [:]
        var apps: [pid_t: AppUsage] = [:]
        for pid in Self.pids() {
            guard let usage = Self.usage(of: pid) else { continue }
            counters[pid] = Counters(time: .now, cpuSeconds: Double(usage.ri_user_time + usage.ri_system_time) * ticksToSeconds,
                                     energy: usage.ri_energy_nj)
            apps[pid] = AppUsage(name: "", memory: usage.ri_phys_footprint, written: usage.ri_diskio_byteswritten)
        }
        let psTime = ContinuousClock.now
        for (pid, seconds) in Self.cpuTimes(in: Command.text("/bin/ps", ["-Axo", "pid=,time="])) where counters[pid] == nil {
            counters[pid] = Counters(time: psTime, cpuSeconds: seconds)
        }
        let traffic = Command.text("/usr/bin/nettop", ["-P", "-x", "-n", "-L", "1", "-J", "bytes_in,bytes_out"])
        for (pid, bytes) in Self.traffic(in: traffic) {
            counters[pid, default: Counters()].network = bytes
        }

        let networkTime = ContinuousClock.now
        defer { last = (networkTime, counters) }
        guard let last else { return nil }
        let networkSeconds = (networkTime - last.networkTime) / .seconds(1)
        let cores = Double(ProcessInfo.processInfo.activeProcessorCount)

        var result: [String: AppUsage] = [:]
        for (pid, new) in counters {
            guard let name = Self.name(of: pid) else { continue }
            var app = result[name] ?? AppUsage(name: name)
            app.memory += apps[pid]?.memory ?? 0
            app.written += apps[pid]?.written ?? 0
            if let old = last.counters[pid] {
                if let start = old.time, let end = new.time, end > start {
                    let seconds = (end - start) / .seconds(1)
                    app.cpu += max(0, new.cpuSeconds - old.cpuSeconds) / seconds / cores
                    app.watts += Double(new.energy - min(old.energy, new.energy)) / 1e9 / seconds
                }
                if networkSeconds > 0 {
                    app.network += Double(new.network - min(old.network, new.network)) / networkSeconds
                }
            }
            result[name] = app
        }
        return Array(result.values)
    }

    private static func pids() -> [pid_t] {
        var pids = [pid_t](repeating: 0, count: Int(proc_listallpids(nil, 0)) + 64)
        let count = Int(proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size)))
        return pids.prefix(max(0, count)).filter { $0 > 0 }
    }

    private static func usage(of pid: pid_t) -> rusage_info_v6? {
        var usage = rusage_info_v6()
        let result = withUnsafeMutablePointer(to: &usage) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V6, $0) }
        }
        return result == 0 ? usage : nil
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

    /// Lines such as "  407 145:57.44": minutes, or hours and minutes, then seconds.
    static func cpuTimes(in text: String) -> [pid_t: Double] {
        var times: [pid_t: Double] = [:]
        for line in text.split(whereSeparator: \.isNewline) {
            let fields = line.split(separator: " ")
            guard fields.count == 2, let pid = pid_t(fields[0]) else { continue }
            times[pid] = fields[1].split(separator: ":").reduce(0) { $0 * 60 + (Double($1) ?? 0) }
        }
        return times
    }

    /// Lines such as "Claude Helper.14364,11326608,18389854,": name and pid, received, sent.
    static func traffic(in text: String) -> [pid_t: UInt64] {
        var bytes: [pid_t: UInt64] = [:]
        for line in text.split(whereSeparator: \.isNewline) {
            let fields = line.split(separator: ",")
            guard fields.count >= 3, let received = UInt64(fields[fields.count - 2]), let sent = UInt64(fields[fields.count - 1]),
                  let pid = fields[fields.count - 3].split(separator: ".").last.flatMap({ pid_t($0) }) else { continue }
            bytes[pid] = received + sent
        }
        return bytes
    }
}

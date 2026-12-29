import Darwin
import Foundation

/// Finds which program owns a connection to the proxy, from the connection's port.
final class ProcessFinder {
    /// The launched program. It and its children are looked at first.
    var root: pid_t?

    func name(ofPort port: UInt16, connectedTo proxyPort: UInt16) -> String {
        var seen = Set<pid_t>()
        if let root {
            for pid in family(of: root) where seen.insert(pid).inserted && owns(pid, port, proxyPort) { return Self.name(of: pid) }
        }
        for pid in Self.allProcesses() where seen.insert(pid).inserted && owns(pid, port, proxyPort) { return Self.name(of: pid) }
        return "Unknown"
    }

    private func family(of root: pid_t) -> [pid_t] {
        var found = [root], next = 0
        while next < found.count, found.count < 2_000 {
            var children = [pid_t](repeating: 0, count: 256)
            let count = proc_listchildpids(found[next], &children, Int32(children.count * MemoryLayout<pid_t>.size))
            if count > 0 { found += children.prefix(Int(count)).filter { $0 > 0 } }
            next += 1
        }
        return found.reversed()   // the newest children make most of the new connections
    }

    private static func allProcesses() -> [pid_t] {
        var pids = [pid_t](repeating: 0, count: Int(proc_listallpids(nil, 0)) + 64)
        let count = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))
        return pids.prefix(max(0, Int(count))).filter { $0 > 0 && $0 != getpid() }
    }

    private func owns(_ pid: pid_t, _ port: UInt16, _ proxyPort: UInt16) -> Bool {
        let size = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0)
        guard size > 0 else { return false }
        let stride = MemoryLayout<proc_fdinfo>.stride
        var files = [proc_fdinfo](repeating: proc_fdinfo(), count: Int(size) / stride + 8)
        let used = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, &files, Int32(files.count * stride))
        for file in files.prefix(max(0, Int(used)) / stride) where file.proc_fdtype == UInt32(PROX_FDTYPE_SOCKET) {
            var info = socket_fdinfo()
            let length = Int32(MemoryLayout<socket_fdinfo>.size)
            guard proc_pidfdinfo(pid, file.proc_fd, PROC_PIDFDSOCKETINFO, &info, length) == length,
                  info.psi.soi_kind == Int32(SOCKINFO_TCP) else { continue }
            let tcp = info.psi.soi_proto.pri_tcp.tcpsi_ini
            if UInt16(truncatingIfNeeded: tcp.insi_lport).byteSwapped == port,
               UInt16(truncatingIfNeeded: tcp.insi_fport).byteSwapped == proxyPort { return true }
        }
        return false
    }

    static func name(of pid: pid_t) -> String {
        var buffer = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        guard proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else { return "Unknown" }
        let path = String(cString: buffer)
        // Claude Code's program file is named after its version.
        if path.contains("/claude/versions/") { return "claude" }
        return (path as NSString).lastPathComponent
    }
}

import Darwin
import Foundation

/// Reads static hardware facts once, plus a few cheap live values.
public enum SystemInfoReader {
    public static func read() -> SystemInfo {
        let process = ProcessInfo.processInfo
        let version = process.operatingSystemVersion
        let versionString = version.patchVersion > 0
            ? "\(version.majorVersion).\(version.minorVersion).\(version.patchVersion)"
            : "\(version.majorVersion).\(version.minorVersion)"

        return SystemInfo(
            chip: Sysctl.string("machdep.cpu.brand_string") ?? "",
            modelIdentifier: Sysctl.string("hw.model") ?? "",
            performanceCores: Sysctl.int("hw.perflevel0.physicalcpu") ?? 0,
            efficiencyCores: Sysctl.int("hw.perflevel1.physicalcpu") ?? 0,
            logicalCores: process.activeProcessorCount,
            physicalMemory: process.physicalMemory,
            osVersion: versionString
        )
    }

    /// Seconds since the system booted.
    public static var uptime: TimeInterval {
        ProcessInfo.processInfo.systemUptime
    }

    /// Memory this app itself uses (the "Memory" column in Activity Monitor).
    public static func appMemoryFootprint() -> UInt64? {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(
            MemoryLayout<task_vm_info_data_t>.stride / MemoryLayout<natural_t>.stride
        )
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(MachTask.current, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return result == KERN_SUCCESS ? info.phys_footprint : nil
    }
}

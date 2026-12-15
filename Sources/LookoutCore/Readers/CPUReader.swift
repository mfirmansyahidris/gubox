import Darwin

/// Reads per-core CPU load from the Mach host. Keeps the previous snapshot,
/// so the first call returns nil and every later call returns usage since the last one.
public final class CPUReader {
    private var previous: [CoreTicks] = []

    public init() {}

    public func read() -> CPUUsage? {
        guard let current = Self.sampleTicks() else { return nil }
        defer { previous = current }
        return CPULoadCalculator.usage(previous: previous, current: current)
    }

    static func sampleTicks() -> [CoreTicks]? {
        var coreCount: natural_t = 0
        var info: processor_info_array_t?
        var infoCount: mach_msg_type_number_t = 0

        let result = host_processor_info(
            mach_host_self(),
            PROCESSOR_CPU_LOAD_INFO,
            &coreCount,
            &info,
            &infoCount
        )
        guard result == KERN_SUCCESS, let info else { return nil }
        defer {
            let size = vm_size_t(Int(infoCount) * MemoryLayout<integer_t>.stride)
            vm_deallocate(MachTask.current, vm_address_t(UInt(bitPattern: info)), size)
        }

        let stride = Int(CPU_STATE_MAX)
        return (0..<Int(coreCount)).map { core in
            let base = core * stride
            func ticks(_ state: Int32) -> UInt32 {
                UInt32(bitPattern: info[base + Int(state)])
            }
            return CoreTicks(
                user: ticks(CPU_STATE_USER),
                system: ticks(CPU_STATE_SYSTEM),
                idle: ticks(CPU_STATE_IDLE),
                nice: ticks(CPU_STATE_NICE)
            )
        }
    }
}

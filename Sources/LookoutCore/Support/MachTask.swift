import Darwin

/// The Mach port of the current task. `mach_task_self_` is a C global set once
/// at process start and never written again, so reading it is safe.
enum MachTask {
    static var current: mach_port_t {
        mach_task_self_
    }
}

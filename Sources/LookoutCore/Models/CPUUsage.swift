/// Share of CPU time spent in each state since the previous sample, from 0 to 1.
public struct CPUUsage: Sendable, Equatable {
    public var user: Double
    public var system: Double
    /// Busy fraction of each logical core, in the order the kernel reports them.
    public var perCore: [Double]

    public init(user: Double, system: Double, perCore: [Double]) {
        self.user = user
        self.system = system
        self.perCore = perCore
    }

    public var total: Double { min(1, user + system) }

    public static let zero = CPUUsage(user: 0, system: 0, perCore: [])
}

/// Cumulative scheduler ticks for one logical core.
public struct CoreTicks: Sendable, Equatable {
    public var user: UInt32
    public var system: UInt32
    public var idle: UInt32
    public var nice: UInt32

    public init(user: UInt32, system: UInt32, idle: UInt32, nice: UInt32) {
        self.user = user
        self.system = system
        self.idle = idle
        self.nice = nice
    }
}

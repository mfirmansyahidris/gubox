/// Turns two tick snapshots into usage fractions. Pure, so it is unit tested.
public enum CPULoadCalculator {
    /// Returns nil when the snapshots cannot be compared (first sample, core count changed).
    /// Counters are 32-bit and may wrap, so differences use wrapping subtraction.
    public static func usage(previous: [CoreTicks], current: [CoreTicks]) -> CPUUsage? {
        guard !current.isEmpty, previous.count == current.count else { return nil }

        var perCore: [Double] = []
        perCore.reserveCapacity(current.count)
        var userTicks = 0.0
        var systemTicks = 0.0
        var allTicks = 0.0

        for (old, new) in zip(previous, current) {
            let user = Double(new.user &- old.user) + Double(new.nice &- old.nice)
            let system = Double(new.system &- old.system)
            let idle = Double(new.idle &- old.idle)
            let total = user + system + idle

            perCore.append(total > 0 ? (user + system) / total : 0)
            userTicks += user
            systemTicks += system
            allTicks += total
        }

        guard allTicks > 0 else {
            return CPUUsage(user: 0, system: 0, perCore: perCore)
        }
        return CPUUsage(user: userTicks / allTicks, system: systemTicks / allTicks, perCore: perCore)
    }
}

/// Converts cumulative counters into per-second rates.
public enum RateCalculator {
    /// Bytes per second between two counter readings. A counter that went backwards
    /// (interface reset, device removed) yields 0 rather than a huge bogus value.
    public static func rate(from old: UInt64, to new: UInt64, seconds: Double) -> Double {
        guard seconds > 0, new >= old else { return 0 }
        return Double(new - old) / seconds
    }

    public static func seconds(_ duration: Duration) -> Double {
        let parts = duration.components
        return Double(parts.seconds) + Double(parts.attoseconds) / 1e18
    }
}

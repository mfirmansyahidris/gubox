import Foundation

/// Locale-aware formatting for every number shown in the UI.
@MainActor
public enum Formatters {
    private static let memoryBytes: ByteCountFormatter = {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .memory
        return formatter
    }()

    private static let fileBytes: ByteCountFormatter = {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter
    }()

    private static let uptime: DateComponentsFormatter = {
        let formatter = DateComponentsFormatter()
        formatter.allowedUnits = [.day, .hour, .minute]
        formatter.unitsStyle = .abbreviated
        formatter.maximumUnitCount = 2
        return formatter
    }()

    public static func percent(_ fraction: Double) -> String {
        fraction.formatted(.percent.precision(.fractionLength(0)))
    }

    public static func memory(_ bytes: UInt64) -> String {
        memoryBytes.string(fromByteCount: Int64(clamping: bytes))
    }

    public static func storage(_ bytes: UInt64) -> String {
        fileBytes.string(fromByteCount: Int64(clamping: bytes))
    }

    public static func rate(_ bytesPerSecond: Double) -> String {
        let bytes = Int64(max(0, bytesPerSecond.rounded()))
        return L10n.Unit.perSecond(fileBytes.string(fromByteCount: bytes))
    }

    /// Short, bounded-width rate for the menu bar: at most three digits, KB/s minimum.
    public static func compactRate(_ bytesPerSecond: Double) -> String {
        let units = ["KB/s", "MB/s", "GB/s"]
        var value = max(0, bytesPerSecond) / 1_000
        var unit = 0
        while value >= 999.5, unit < units.count - 1 {
            value /= 1_000
            unit += 1
        }
        let number = value < 9.95
            ? String(format: "%.1f", locale: .current, value)
            : String(format: "%.0f", locale: .current, value)
        return "\(number) \(units[unit])"
    }

    /// The widest string `compactRate` can return, used to size fixed slots.
    public static let widestCompactRate = "999 MB/s"

    public static func duration(_ seconds: TimeInterval) -> String {
        uptime.string(from: seconds) ?? ""
    }
}

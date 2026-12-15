import Foundation

/// Locale-aware formatting for every number shown in the UI.
@MainActor
enum Formatters {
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

    static func percent(_ fraction: Double) -> String {
        fraction.formatted(.percent.precision(.fractionLength(0)))
    }

    static func memory(_ bytes: UInt64) -> String {
        memoryBytes.string(fromByteCount: Int64(clamping: bytes))
    }

    static func storage(_ bytes: UInt64) -> String {
        fileBytes.string(fromByteCount: Int64(clamping: bytes))
    }

    static func rate(_ bytesPerSecond: Double) -> String {
        let bytes = Int64(max(0, bytesPerSecond.rounded()))
        return L10n.Unit.perSecond(fileBytes.string(fromByteCount: bytes))
    }

    static func duration(_ seconds: TimeInterval) -> String {
        uptime.string(from: seconds) ?? ""
    }
}

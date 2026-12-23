import Foundation

/// The battery's charge at one moment.
public struct BatterySample: Equatable, Sendable {
    public var date: Date
    /// 0...1
    public var level: Double
    /// On the charger, charging or not.
    public var onPower: Bool

    public init(date: Date, level: Double, onPower: Bool) {
        self.date = date
        self.level = level
        self.onPower = onPower
    }
}

/// Past charge levels, from the power log macOS keeps for about a week. Nothing has to run
/// in the background to collect them, and reading it needs no permission.
public enum BatteryHistoryReader {
    /// Oldest first. Takes a second or two.
    public static func read(since start: Date) -> [BatterySample] {
        // The whole log is several megabytes; grep keeps them out of this process.
        let log = Command.text("/bin/sh", ["-c", "/usr/bin/pmset -g log | /usr/bin/grep -a 'Charge:'"])
        return samples(in: log).filter { $0.date >= start }
    }

    /// Lines such as "2026-12-23 21:48:10 +0800 Assertions … Using AC(Charge: 62)".
    static func samples(in log: String) -> [BatterySample] {
        let line = /^(\d{4}-\d\d-\d\d \d\d:\d\d:\d\d [+-]\d{4}) .*Using (AC|Batt|BATT) ?\(Charge: ?(\d+)/
        let dates = DateFormatter()
        dates.locale = Locale(identifier: "en_US_POSIX")
        dates.dateFormat = "yyyy-MM-dd HH:mm:ss Z"
        return log.split(whereSeparator: \.isNewline).compactMap { text in
            guard let match = text.prefixMatch(of: line), let date = dates.date(from: String(match.1)),
                  let percent = Int(match.3), (0...100).contains(percent) else { return nil }
            return BatterySample(date: date, level: Double(percent) / 100, onPower: match.2 == "AC")
        }
        .sorted { $0.date < $1.date }
    }
}

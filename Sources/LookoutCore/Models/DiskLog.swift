import Foundation

/// The write counters at one moment.
public struct DiskWriteSample: Codable, Sendable, Equatable {
    public var date: Date
    /// Written to the SSD in its whole life.
    public var written: UInt64
    /// Written to swap since the Mac started.
    public var swap: UInt64
    /// Changes with every start of the Mac, which resets `swap`.
    public var boot: String

    public init(date: Date, written: UInt64, swap: UInt64, boot: String) {
        self.date = date
        self.written = written
        self.swap = swap
        self.boot = boot
    }
}

/// Bytes written per day, worked out from samples: macOS keeps no such history. What
/// was written between two samples is spread over the days between them, by time.
public struct DiskLog: Codable, Sendable, Equatable {
    public struct Day: Codable, Sendable, Equatable {
        public var written: UInt64 = 0
        /// The part of `written` that was swap.
        public var swap: UInt64 = 0
        /// From samples more than a day apart, so an average.
        public var isEstimate = false
    }

    /// By the start of the day.
    public private(set) var days: [Date: Day] = [:]
    public private(set) var last: DiskWriteSample?
    private static let daysKept = 60

    public init() {}

    public mutating func add(_ sample: DiskWriteSample, calendar: Calendar = .current) {
        defer { last = sample }
        guard let last, sample.date > last.date, sample.written >= last.written else { return }
        let written = sample.written - last.written
        // After a restart, only what the new session swapped is known.
        let swapped = sample.boot == last.boot && sample.swap >= last.swap ? sample.swap - last.swap : sample.swap
        let swap = min(swapped, written)
        let length = sample.date.timeIntervalSince(last.date)
        let isEstimate = length > 86_400
        var from = last.date
        while from < sample.date {
            let day = calendar.startOfDay(for: from)
            guard let next = calendar.date(byAdding: .day, value: 1, to: day), next > from else { break }
            let share = min(next, sample.date).timeIntervalSince(from) / length
            days[day, default: Day()].written += UInt64(Double(written) * share)
            days[day]?.swap += UInt64(Double(swap) * share)
            if isEstimate { days[day]?.isEstimate = true }
            from = next
        }
        if let oldest = calendar.date(byAdding: .day, value: -Self.daysKept, to: sample.date) {
            days = days.filter { $0.key >= oldest }
        }
    }

    /// The last `count` days up to `date`, oldest first; nil for a day nothing is known of.
    public func recent(_ count: Int, until date: Date = Date(), calendar: Calendar = .current) -> [(date: Date, day: Day?)] {
        let today = calendar.startOfDay(for: date)
        return (0..<count).reversed().compactMap { back in
            calendar.date(byAdding: .day, value: -back, to: today).map { ($0, days[$0]) }
        }
    }
}

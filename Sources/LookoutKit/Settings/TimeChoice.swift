import Foundation

/// A length of time as the island's choices show it: "30 s", "1 min 30 s", "5 min",
/// "1 h 30", "2 h".
public enum TimeChoice {
    /// The units a time can be typed in.
    public enum Unit: Int, CaseIterable, Identifiable, Sendable {
        case seconds = 1
        case minutes = 60
        case hours = 3600

        public var id: Int { rawValue }

        public var title: String {
            switch self {
            case .seconds: L10n.Island.unitSeconds
            case .minutes: L10n.Island.unitMinutes
            case .hours: L10n.Island.unitHours
            }
        }
    }

    public static func label(seconds: Int) -> String {
        if seconds < 60 { return L10n.Island.secondsShort(seconds) }
        if seconds < 3600 {
            let minutes = seconds / 60, rest = seconds % 60
            return rest == 0 ? L10n.Island.minutes(minutes) : "\(L10n.Island.minutes(minutes)) \(L10n.Island.secondsShort(rest))"
        }
        let hours = seconds / 3600, minutes = (seconds % 3600) / 60
        return minutes == 0 ? "\(hours) h" : "\(hours) h \(minutes)"
    }
}

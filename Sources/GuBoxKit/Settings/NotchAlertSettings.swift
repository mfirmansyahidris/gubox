import Foundation

/// How an alert shows on the notch.
public enum NotchAlertStyle: String, CaseIterable, Identifiable, Codable, Sendable {
    /// The notch widens into a pill: an icon on the left of the camera, text on the right.
    case pill
    /// A small card drops below the notch.
    case card

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .pill: L10n.Alerts.stylePill
        case .card: L10n.Alerts.styleCard
        }
    }
}

/// The kinds of alert, for the dashboard's preview.
public enum NotchAlertKind: String, CaseIterable, Identifiable, Sendable {
    case timer, keepAwake, batteryLow, charger, charged, hot, cpu, memory, disk
    public var id: String { rawValue }
}

/// Which alerts guBOX Notch shows, and when. Saved as one value.
public struct NotchAlertSettings: Equatable, Codable, Sendable {
    public var style: NotchAlertStyle = .pill
    /// A coloured line round the alert, by how urgent it is.
    public var lightEdge = false
    /// How long an alert shows. Critical ones stay until clicked.
    public var seconds = 4

    public var batteryLow = true
    /// Battery levels, in percent, that each raise an alert once while on battery.
    public var batteryLevels = [20, 10, 5]
    public var charger = true
    public var charged = false
    public var hot = true
    public var cpu = true
    public var cpuPercent = 80
    public var memory = false
    public var disk = true
    public var diskGB = 10
    /// The timer ran out: an alert that stays until dismissed.
    public var timer = true
    /// Play the sound again every few seconds, for up to a minute, until dismissed.
    public var timerRepeat = true
    /// Keep awake ran out: an alert that stays until dismissed.
    public var keepAwake = true
    /// Other apps and scripts may show alerts with a `gubox://alert` link.
    public var otherApps = false

    public static let secondsRange = 2...15
    public static let cpuRange = 50...95
    public static let diskRange = 1...100
    public static let batteryLevelRange = 1...95
    public static let maxBatteryLevels = 5

    public init() {}

    private enum CodingKeys: String, CodingKey {
        case style, lightEdge, seconds, batteryLow, batteryLevels, charger, charged, hot, cpu, cpuPercent
        case memory, disk, diskGB, timer, timerRepeat, keepAwake, otherApps
    }

    /// Each value read on its own: one missing (saved by an older version) keeps its default.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func read<T: Decodable>(_ key: CodingKeys, _ value: inout T) {
            if let found = try? c.decodeIfPresent(T.self, forKey: key) { value = found }
        }
        read(.style, &style)
        read(.lightEdge, &lightEdge)
        read(.seconds, &seconds)
        read(.batteryLow, &batteryLow)
        read(.batteryLevels, &batteryLevels)
        read(.charger, &charger)
        read(.charged, &charged)
        read(.hot, &hot)
        read(.cpu, &cpu)
        read(.cpuPercent, &cpuPercent)
        read(.memory, &memory)
        read(.disk, &disk)
        read(.diskGB, &diskGB)
        read(.timer, &timer)
        read(.timerRepeat, &timerRepeat)
        read(.keepAwake, &keepAwake)
        read(.otherApps, &otherApps)
    }

    /// Levels in range, without repeats, highest first.
    public static func tidyLevels(_ levels: [Int]) -> [Int] {
        Array(Set(levels.filter { batteryLevelRange.contains($0) })).sorted(by: >).prefix(maxBatteryLevels).map { $0 }
    }

    /// Values brought back in range, as a saved value from an older version may not be.
    public func tidied() -> NotchAlertSettings {
        var copy = self
        copy.seconds = seconds.clamped(to: Self.secondsRange)
        copy.cpuPercent = cpuPercent.clamped(to: Self.cpuRange)
        copy.diskGB = diskGB.clamped(to: Self.diskRange)
        copy.batteryLevels = Self.tidyLevels(batteryLevels)
        return copy
    }

    /// Anything to watch at all. The timer's and keep awake's need no watching: they say so.
    public var anyOn: Bool { batteryLow || charger || charged || hot || cpu || memory || disk }
}

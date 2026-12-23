import Foundation
import IOKit.ps

/// Charge level of the internal battery. Nil on Macs without one. Needs no permission.
public enum BatteryReader {
    public struct Status: Equatable, Sendable {
        public var level: Double
        public var isCharging: Bool
        /// On the charger, charging or not.
        public var onPower: Bool = false
        /// Full, or held at the charge limit.
        public var isCharged: Bool = false
        /// Minutes until empty on battery, or until full on the charger; nil while
        /// macOS is still working it out.
        public var minutesLeft: Int?
    }

    public static func read() -> Status? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for source in sources {
            guard let description = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  description[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let current = description[kIOPSCurrentCapacityKey] as? Int,
                  let maximum = description[kIOPSMaxCapacityKey] as? Int, maximum > 0 else { continue }
            let onPower = description[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue
            let minutes = description[onPower ? kIOPSTimeToFullChargeKey : kIOPSTimeToEmptyKey] as? Int
            return Status(level: Double(current) / Double(maximum),
                          isCharging: description[kIOPSIsChargingKey] as? Bool ?? false,
                          onPower: onPower,
                          isCharged: description[kIOPSIsChargedKey] as? Bool ?? false,
                          minutesLeft: minutes.flatMap { $0 > 0 ? $0 : nil })
        }
        return nil
    }

    /// How worn the battery is, with the same figures as System Settings.
    public struct Health: Equatable, Sendable {
        /// What it holds now compared with when it was new, 0...1.
        public var capacity: Double
        public var cycles: Int
        /// macOS sees nothing to repair.
        public var isNormal: Bool
    }

    /// Runs `system_profiler`, so not on the main thread. Takes about 0.1 seconds.
    public static func readHealth() -> Health? {
        Command.output("/usr/sbin/system_profiler", ["SPPowerDataType", "-json"]).flatMap(health(in:))
    }

    static func health(in report: Data) -> Health? {
        guard let report = try? JSONSerialization.jsonObject(with: report) as? [String: Any],
              let sections = report["SPPowerDataType"] as? [[String: Any]],
              let info = sections.lazy.compactMap({ $0["sppower_battery_health_info"] as? [String: Any] }).first,
              let capacity = (info["sppower_battery_health_maximum_capacity"] as? String).flatMap({ Int($0.dropLast()) }),
              let cycles = info["sppower_battery_cycle_count"] as? Int else { return nil }
        return Health(capacity: Double(capacity) / 100, cycles: cycles,
                      isNormal: info["sppower_battery_health"] as? String == "Good")
    }
}

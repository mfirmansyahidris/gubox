import Foundation
import IOKit.ps

/// Charge level of the internal battery. Nil on Macs without one. Needs no permission.
public enum BatteryReader {
    public struct Status: Equatable, Sendable {
        public var level: Double
        public var isCharging: Bool
    }

    public static func read() -> Status? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for source in sources {
            guard let description = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  description[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let current = description[kIOPSCurrentCapacityKey] as? Int,
                  let maximum = description[kIOPSMaxCapacityKey] as? Int, maximum > 0 else { continue }
            return Status(level: Double(current) / Double(maximum),
                          isCharging: description[kIOPSIsChargingKey] as? Bool ?? false)
        }
        return nil
    }
}

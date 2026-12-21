import Foundation
import IOKit
import IOKit.hid

/// Mice and trackpads connected to this Mac, read from the I/O Registry. Needs no
/// permission: it only lists devices and never opens them.
public enum PointingDeviceReader {
    public enum Kind: Sendable {
        case mouse
        case trackpad
    }

    public struct Device: Hashable, Sendable {
        public var name: String
        public var kind: Kind
        public var isBuiltIn: Bool
    }

    public static func connected() -> [Device] {
        let matching: [String: Any] = [
            kIOHIDPrimaryUsagePageKey: kHIDPage_GenericDesktop,
            kIOHIDPrimaryUsageKey: kHIDUsage_GD_Mouse,
        ]
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, matching as CFDictionary, &iterator) == KERN_SUCCESS else {
            return []
        }
        defer { IOObjectRelease(iterator) }

        var devices: [Device] = []
        while case let service = IOIteratorNext(iterator), service != 0 {
            defer { IOObjectRelease(service) }
            guard let name = property(kIOHIDProductKey, of: service) as? String, !name.isEmpty else { continue }
            let builtIn = property(kIOHIDBuiltInKey, of: service) as? Bool ?? false
            let kind: Kind = builtIn || name.localizedCaseInsensitiveContains("trackpad") ? .trackpad : .mouse
            // One physical device can show up as several HID services.
            if let index = devices.firstIndex(where: { $0.name == name && $0.kind == kind }) {
                devices[index].isBuiltIn = devices[index].isBuiltIn || builtIn
            } else {
                devices.append(Device(name: name, kind: kind, isBuiltIn: builtIn))
            }
        }
        return devices
    }

    private static func property(_ key: String, of service: io_object_t) -> Any? {
        IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
    }
}

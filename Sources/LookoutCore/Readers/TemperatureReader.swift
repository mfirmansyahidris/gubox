import Foundation
import IOKit

/// A group of temperature sensors.
public enum TemperatureSensor: String, CaseIterable, Sendable {
    /// SoC die sensors (CPU and GPU clusters). Reported as the hottest one.
    case chip
    /// SSD controller (NAND channels).
    case ssd
    /// Battery gas gauge.
    case battery

    /// Product-name prefix of the HID services in this group.
    var productPrefix: String {
        switch self {
        case .chip: "PMU tdie"
        case .ssd: "NAND"
        case .battery: "gas gauge battery"
        }
    }
}

/// Reads temperatures on Apple silicon through the IOHIDEventSystem, the same source
/// powermetrics and most monitors use. The API is private but stable and needs no
/// entitlement outside the sandbox.
///
/// Each sensor read costs roughly 0.8 ms, so only the requested groups are read,
/// and callers should not read more often than every few seconds.
public final class TemperatureReader {
    private let client: HIDClient?
    private var services: [TemperatureSensor: [OpaquePointer]] = [:]

    public init() {
        client = HIDClient()
    }

    /// Celsius per requested group; a group without readable sensors is left out.
    public func read(_ sensors: Set<TemperatureSensor>) -> [TemperatureSensor: Double] {
        guard let client, !sensors.isEmpty else { return [:] }
        if services.isEmpty {
            services = client.servicesByGroup()
        }
        var result: [TemperatureSensor: Double] = [:]
        for sensor in sensors {
            let values = (services[sensor] ?? []).compactMap(client.temperature(of:))
                .filter { $0 > 0 && $0 < 150 }
            switch sensor {
            case .chip: result[sensor] = values.max()
            case .ssd, .battery: result[sensor] = values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
            }
        }
        return result
    }
}

// MARK: - IOHIDEventSystem bridge

private typealias ClientRef = OpaquePointer
@_silgen_name("IOHIDEventSystemClientCreate")
private func IOHIDEventSystemClientCreate(_ allocator: CFAllocator?) -> ClientRef?
@_silgen_name("IOHIDEventSystemClientSetMatching")
private func IOHIDEventSystemClientSetMatching(_ client: ClientRef, _ matching: CFDictionary) -> Int32
@_silgen_name("IOHIDEventSystemClientCopyServices")
private func IOHIDEventSystemClientCopyServices(_ client: ClientRef) -> CFArray?
@_silgen_name("IOHIDServiceClientCopyProperty")
private func IOHIDServiceClientCopyProperty(_ service: OpaquePointer, _ key: CFString) -> CFTypeRef?
@_silgen_name("IOHIDServiceClientCopyEvent")
private func IOHIDServiceClientCopyEvent(_ service: OpaquePointer, _ type: Int64, _ options: Int32, _ timestamp: Int64) -> OpaquePointer?
@_silgen_name("IOHIDEventGetFloatValue")
private func IOHIDEventGetFloatValue(_ event: OpaquePointer, _ field: Int32) -> Double

private final class HIDClient {
    private static let temperatureEvent: Int64 = 15
    private let client: ClientRef
    /// Keeps the services array (and so every service) alive.
    private var servicesArray: CFArray?

    init?() {
        guard let client = IOHIDEventSystemClientCreate(kCFAllocatorDefault) else { return nil }
        // Apple vendor page, temperature sensor usage.
        _ = IOHIDEventSystemClientSetMatching(client, ["PrimaryUsagePage": 0xFF00, "PrimaryUsage": 5] as CFDictionary)
        self.client = client
    }

    func servicesByGroup() -> [TemperatureSensor: [OpaquePointer]] {
        guard let array = IOHIDEventSystemClientCopyServices(client) else { return [:] }
        servicesArray = array
        var groups: [TemperatureSensor: [OpaquePointer]] = [:]
        for index in 0..<CFArrayGetCount(array) {
            guard let raw = CFArrayGetValueAtIndex(array, index) else { continue }
            let service = OpaquePointer(raw)
            let name = IOHIDServiceClientCopyProperty(service, "Product" as CFString) as? String ?? ""
            if let sensor = TemperatureSensor.allCases.first(where: { name.hasPrefix($0.productPrefix) }) {
                groups[sensor, default: []].append(service)
            }
        }
        return groups
    }

    func temperature(of service: OpaquePointer) -> Double? {
        guard let event = IOHIDServiceClientCopyEvent(service, Self.temperatureEvent, 0, 0) else { return nil }
        defer { Unmanaged<AnyObject>.fromOpaque(UnsafeRawPointer(event)).release() }
        return IOHIDEventGetFloatValue(event, Int32(Self.temperatureEvent << 16))
    }
}

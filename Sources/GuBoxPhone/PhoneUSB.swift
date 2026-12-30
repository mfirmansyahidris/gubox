import Foundation
import IOKit
import IOUSBHost

/// A phone on this Mac's USB ports.
struct FoundPhone: Equatable {
    /// Stays the same until the phone is unplugged or its USB mode changes.
    let id: UInt64
    let name: String
    /// It offers its files over MTP. Otherwise it only charges, and is known by its debugging interface.
    let offersFiles: Bool
}

enum PhoneUSB {
    private static let apple = 0x05AC

    static func find() -> FoundPhone? {
        let phones = interfaces().compactMap { service -> FoundPhone? in
            defer { IOObjectRelease(service) }
            guard value(service, "idVendor") as? Int != apple else { return nil }
            // Android names the interface; cameras have the same class but not the name.
            let isMTP = (value(service, "kUSBString") as? String)?.uppercased().contains("MTP") == true
            let isDebugging = value(service, "bInterfaceClass") as? Int == 255
                && value(service, "bInterfaceSubClass") as? Int == 66
            guard isMTP || isDebugging else { return nil }
            var id: UInt64 = 0
            IORegistryEntryGetRegistryEntryID(service, &id)
            let name = (value(service, "USB Product Name") as? String)?.trimmingCharacters(in: .whitespaces)
            return FoundPhone(id: id, name: name.flatMap { $0.isEmpty ? nil : $0 } ?? "Android", offersFiles: isMTP)
        }
        return phones.first(where: \.offersFiles) ?? phones.first
    }

    /// Opens the phone's files. macOS's own photo service gives way; another app doesn't have to.
    static func open(_ phone: FoundPhone) throws -> MTPLink {
        for attempt in 0..<5 {
            let service = IOServiceGetMatchingService(kIOMainPortDefault, IORegistryEntryIDMatching(phone.id))
            guard service != 0 else { throw PhoneError.lost }
            defer { IOObjectRelease(service) }
            if let link = try? USBLink(service, seizes: attempt > 0 && isHeldByMacOS(service)) { return link }
            Thread.sleep(forTimeInterval: 0.5)
        }
        throw PhoneError.inUse
    }

    private static func isHeldByMacOS(_ service: io_service_t) -> Bool {
        var iterator: io_iterator_t = 0
        guard IORegistryEntryCreateIterator(service, kIOServicePlane, IOOptionBits(kIORegistryIterateRecursively), &iterator) == 0 else { return false }
        defer { IOObjectRelease(iterator) }
        var isHeld = false
        while case let child = IOIteratorNext(iterator), child != 0 {
            defer { IOObjectRelease(child) }
            let user = IORegistryEntryCreateCFProperty(child, "IOUserClientCreator" as CFString, nil, 0)?.takeRetainedValue() as? String ?? ""
            if ["ptpcamera", "mscamera", "icdd"].contains(where: user.contains) { isHeld = true }
        }
        return isHeld
    }

    private static func interfaces() -> [io_service_t] {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOUSBHostInterface"), &iterator) == 0 else { return [] }
        defer { IOObjectRelease(iterator) }
        var found: [io_service_t] = []
        while case let service = IOIteratorNext(iterator), service != 0 { found.append(service) }
        return found
    }

    /// The interface's own value, or that of the phone it belongs to.
    private static func value(_ service: io_service_t, _ key: String) -> Any? {
        IORegistryEntrySearchCFProperty(service, kIOServicePlane, key as CFString, kCFAllocatorDefault,
                                        IOOptionBits(kIORegistryIterateRecursively | kIORegistryIterateParents))
    }
}

/// Calls back on `queue` when a USB interface comes or goes. Costs nothing in between.
final class USBWatcher {
    private let port = IONotificationPortCreate(kIOMainPortDefault)
    private var iterators: [io_iterator_t] = []
    private let onChange: () -> Void

    init(queue: DispatchQueue, onChange: @escaping () -> Void) {
        self.onChange = onChange
        IONotificationPortSetDispatchQueue(port, queue)
        let me = Unmanaged.passUnretained(self).toOpaque()
        for kind in [kIOFirstMatchNotification, kIOTerminatedNotification] {
            var iterator: io_iterator_t = 0
            let callback: IOServiceMatchingCallback = { me, iterator in
                USBWatcher.empty(iterator)
                guard let me else { return }
                Unmanaged<USBWatcher>.fromOpaque(me).takeUnretainedValue().onChange()
            }
            guard IOServiceAddMatchingNotification(port, kind, IOServiceMatching("IOUSBHostInterface"), callback, me, &iterator) == 0 else { continue }
            Self.empty(iterator)
            iterators.append(iterator)
        }
    }

    deinit {
        iterators.forEach { IOObjectRelease($0) }
        IONotificationPortDestroy(port)
    }

    /// macOS only tells about the next one once these have been read.
    private static func empty(_ iterator: io_iterator_t) {
        while case let service = IOIteratorNext(iterator), service != 0 { IOObjectRelease(service) }
    }
}

private final class USBLink: MTPLink {
    let packetSize: Int
    private let interface: IOUSBHostInterface
    private let input: IOUSBHostPipe
    private let output: IOUSBHostPipe
    private let buffer = NSMutableData(length: 1 << 20)!

    init(_ service: io_service_t, seizes: Bool) throws {
        interface = try IOUSBHostInterface(__ioService: service, options: seizes ? .deviceSeize : [], queue: nil, interestHandler: nil)
        let configuration = interface.configurationDescriptor
        let bytes = UnsafeRawBufferPointer(start: configuration, count: Int(configuration.pointee.wTotalLength))
        let ends = BulkEndpoints(Array(bytes), interface: interface.interfaceDescriptor.pointee.bInterfaceNumber)
        guard let ends else {
            interface.destroy()
            throw PhoneError.notSupported
        }
        packetSize = ends.packetSize
        do {
            input = try interface.copyPipe(withAddress: ends.input)
            output = try interface.copyPipe(withAddress: ends.output)
        } catch {
            interface.destroy()
            throw error
        }
    }

    func send(_ data: Data, timeout: TimeInterval) throws {
        var sent = 0
        try output.__sendIORequest(with: data.isEmpty ? nil : NSMutableData(data: data), bytesTransferred: &sent, completionTimeout: timeout)
        guard sent == data.count else { throw PhoneError.lost }
    }

    func receive(timeout: TimeInterval) throws -> Data {
        var count = 0
        try input.__sendIORequest(with: buffer, bytesTransferred: &count, completionTimeout: timeout)
        return Data(bytes: buffer.bytes, count: count)
    }

    func close() { interface.destroy() }
}

/// The two endpoints files go through, from the USB configuration descriptor.
struct BulkEndpoints: Equatable {
    var input = 0
    var output = 0
    var packetSize = 512

    init?(_ bytes: [UInt8], interface: UInt8) {
        var offset = 0, isInside = false
        while offset + 2 <= bytes.count, bytes[offset] >= 2, offset + Int(bytes[offset]) <= bytes.count {
            let length = Int(bytes[offset]), kind = bytes[offset + 1]
            if kind == 4, length >= 9 { isInside = bytes[offset + 2] == interface && bytes[offset + 3] == 0 }
            if kind == 5, length >= 7, isInside, bytes[offset + 3] & 3 == 2 {
                let address = Int(bytes[offset + 2])
                if address & 0x80 != 0 {
                    input = address
                } else {
                    output = address
                    packetSize = Int(bytes[offset + 4]) | Int(bytes[offset + 5]) << 8
                }
            }
            offset += length
        }
        if input == 0 || output == 0 || packetSize == 0 { return nil }
    }
}

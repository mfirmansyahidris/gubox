import Foundation
import IOKit

/// Reads the internal SSD's health log through macOS's NVMe SMART interface, as
/// smartmontools does. Needs no permission. Nil when the drive has no such log.
public enum SSDHealthReader {
    // The interface has no public header; these IDs and its layout are as in smartmontools.
    private static var userClient: CFUUID { uuid("AA0FA6F9-C2D6-457F-B10B-59A13253292F") }
    private static var interface: CFUUID { uuid("CCD1DB19-FD9A-4DAF-BF95-12454B230AB6") }
    private static var plugIn: CFUUID { uuid("C244E858-109C-11D4-91D4-0050E4C6426F") }
    /// Where SMARTReadData sits in the interface: after IUnknown's four pointers and
    /// the padded version and revision.
    private static let readDataOffset = 40

    private typealias ReadData = @convention(c) (UnsafeMutableRawPointer, UnsafeMutableRawPointer) -> IOReturn

    private static func uuid(_ text: String) -> CFUUID { CFUUIDCreateFromString(nil, text as CFString) }

    public static func read() -> SSDHealth? {
        var iterator: io_iterator_t = 0
        let matching = [kIOPropertyMatchKey: ["NVMe SMART Capable": true]] as CFDictionary
        guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(iterator) }
        while case let service = IOIteratorNext(iterator), service != 0 {
            defer { IOObjectRelease(service) }
            if let log = readLog(service), let health = SSDHealth(log: log) { return health }
        }
        return nil
    }

    private static func readLog(_ service: io_service_t) -> [UInt8]? {
        var plug: UnsafeMutablePointer<UnsafeMutablePointer<IOCFPlugInInterface>?>?
        var score: Int32 = 0
        guard IOCreatePlugInInterfaceForService(service, userClient, plugIn, &plug, &score) == KERN_SUCCESS,
              let plug, let functions = plug.pointee?.pointee else { return nil }
        defer { IODestroyPlugInInterface(plug) }
        var found: LPVOID?
        guard functions.QueryInterface(plug, CFUUIDGetUUIDBytes(interface), &found) == S_OK, let found else { return nil }
        let table = found.load(as: UnsafeRawPointer.self)
        // IUnknown: reserved, QueryInterface, AddRef, Release.
        typealias Release = @convention(c) (UnsafeMutableRawPointer) -> UInt32
        defer { _ = table.load(fromByteOffset: 24, as: Release.self)(found) }
        var log = [UInt8](repeating: 0, count: 512)
        let result = log.withUnsafeMutableBytes { table.load(fromByteOffset: readDataOffset, as: ReadData.self)(found, $0.baseAddress!) }
        return result == kIOReturnSuccess ? log : nil
    }
}

import Testing
@testable import LookoutCore

@Suite("Pointing device reader")
struct PointingDeviceReaderTests {
    @Test func listsDevicesWithNames() {
        let devices = PointingDeviceReader.connected()
        // A Mac may have no pointing device attached (CI); any device listed has a name.
        #expect(devices.allSatisfy { !$0.name.isEmpty })
        print("Pointing devices:", devices)
    }
}

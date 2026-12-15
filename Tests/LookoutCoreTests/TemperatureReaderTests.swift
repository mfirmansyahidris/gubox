import Testing
@testable import LookoutCore

@Suite("Temperature reader")
struct TemperatureReaderTests {
    @Test func readsPlausibleChipTemperature() {
        let values = TemperatureReader().read([.chip])
        // CI machines or VMs may have no sensors; when there is a value it must be plausible.
        if let chip = values[.chip] {
            #expect(chip > 10 && chip < 120)
        }
    }

    @Test func emptyRequestReadsNothing() {
        #expect(TemperatureReader().read([]).isEmpty)
    }
}

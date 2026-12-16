import Testing
@testable import LookoutCore

struct RateScaleTests {
    @Test func staysAtFloorForSlowTraffic() {
        var scale = RateScale(floor: 2_000_000, memory: nil)
        scale.add(50_000)
        #expect(scale.reference == 2_000_000)
    }

    @Test func risesWithFasterNetworkAndResets() {
        var scale = RateScale(floor: 2_000_000, memory: nil)
        scale.add(9_000_000)
        scale.add(100)
        #expect(scale.reference == 9_000_000)
        scale.reset()
        #expect(scale.reference == 2_000_000)
    }

    @Test func neverAboveLinkSpeedButNeverBelowFloor() {
        var scale = RateScale(floor: 2_000_000, memory: nil)
        scale.cap = 5_000_000
        scale.add(40_000_000)
        #expect(scale.reference == 5_000_000)
        scale.cap = 1_000_000
        #expect(scale.reference == 2_000_000)
    }

    @Test func forgetsOldPeaksAfterMemory() {
        var scale = RateScale(floor: 1, memory: 3)
        scale.add(90)
        scale.add(10)
        scale.add(10)
        #expect(scale.reference == 90)
        scale.add(10)
        #expect(scale.reference == 10)
    }
}

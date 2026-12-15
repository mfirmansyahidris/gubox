import Testing
@testable import LookoutCore

struct CPULoadCalculatorTests {
    @Test func returnsNilForFirstSample() {
        let current = [CoreTicks(user: 10, system: 5, idle: 85, nice: 0)]
        #expect(CPULoadCalculator.usage(previous: [], current: current) == nil)
    }

    @Test func computesUserAndSystemShare() throws {
        let previous = [CoreTicks(user: 100, system: 50, idle: 850, nice: 0)]
        let current = [CoreTicks(user: 130, system: 60, idle: 910, nice: 0)]

        let usage = try #require(CPULoadCalculator.usage(previous: previous, current: current))

        #expect(usage.user == 0.3)
        #expect(usage.system == 0.1)
        #expect(abs(usage.total - 0.4) < 1e-9)
        #expect(usage.perCore.count == 1)
    }

    @Test func countsNiceAsUserTime() throws {
        let previous = [CoreTicks(user: 0, system: 0, idle: 0, nice: 0)]
        let current = [CoreTicks(user: 10, system: 0, idle: 80, nice: 10)]

        let usage = try #require(CPULoadCalculator.usage(previous: previous, current: current))

        #expect(usage.user == 0.2)
    }

    @Test func handlesCounterWraparound() throws {
        let previous = [CoreTicks(user: UInt32.max - 9, system: 0, idle: 0, nice: 0)]
        let current = [CoreTicks(user: 10, system: 0, idle: 20, nice: 0)]

        let usage = try #require(CPULoadCalculator.usage(previous: previous, current: current))

        // 20 user ticks across the wrap, 20 idle ticks.
        #expect(usage.user == 0.5)
    }

    @Test func idleIntervalIsZeroNotNaN() throws {
        let ticks = [CoreTicks(user: 5, system: 5, idle: 5, nice: 0)]

        let usage = try #require(CPULoadCalculator.usage(previous: ticks, current: ticks))

        #expect(usage.total == 0)
        #expect(usage.perCore == [0])
    }
}

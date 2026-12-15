import Testing
@testable import LookoutCore

struct RateCalculatorTests {
    @Test func computesBytesPerSecond() {
        #expect(RateCalculator.rate(from: 1_000, to: 3_000, seconds: 2) == 1_000)
    }

    @Test func counterResetYieldsZero() {
        #expect(RateCalculator.rate(from: 5_000, to: 100, seconds: 1) == 0)
    }

    @Test func zeroElapsedTimeYieldsZero() {
        #expect(RateCalculator.rate(from: 0, to: 100, seconds: 0) == 0)
    }

    @Test func convertsDurationToSeconds() {
        #expect(RateCalculator.seconds(.milliseconds(1_500)) == 1.5)
    }
}

struct HistoryTests {
    @Test func dropsOldestValueWhenFull() {
        var history = History<Int>(capacity: 3)
        for value in 1...5 {
            history.append(value)
        }
        #expect(history.values == [3, 4, 5])
        #expect(history.latest == 5)
    }
}

struct ReaderSmokeTests {
    @Test func memoryReaderReturnsPlausibleValues() throws {
        let memory = try #require(MemoryReader().read())
        #expect(memory.total > 0)
        #expect(memory.used <= memory.total)
    }

    @Test func cpuReaderReportsEveryCore() throws {
        let reader = CPUReader()
        _ = reader.read()
        let usage = try #require(reader.read())
        #expect(usage.perCore.count == SystemInfoReader.read().logicalCores)
    }

    @Test func diskReaderReportsStartupVolume() throws {
        let disk = try #require(DiskReader().read())
        #expect(disk.totalCapacity > disk.availableCapacity)
    }
}

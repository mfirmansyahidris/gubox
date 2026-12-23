import Foundation
import Testing
@testable import LookoutCore

struct DiskWearTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()
    private func at(_ day: Int, _ hour: Int) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 5, day: day, hour: hour))!
    }
    private func sample(_ day: Int, _ hour: Int, _ written: UInt64, _ swap: UInt64, boot: String = "a") -> DiskWriteSample {
        DiskWriteSample(date: at(day, hour), written: written, swap: swap, boot: boot)
    }
    private func log(_ samples: DiskWriteSample...) -> DiskLog {
        var log = DiskLog()
        samples.forEach { log.add($0, calendar: calendar) }
        return log
    }

    @Test func firstSampleOnlyStartsTheLog() {
        #expect(log(sample(1, 9, 1000, 10)).days.isEmpty)
    }

    @Test func addsUpWithinADay() {
        let day = log(sample(1, 9, 1000, 100), sample(1, 10, 1500, 300), sample(1, 11, 1600, 350)).days[at(1, 0)]
        #expect(day == DiskLog.Day(written: 600, swap: 250))
    }

    @Test func splitsAcrossMidnightByTime() {
        let days = log(sample(1, 21, 0, 0), sample(2, 9, 1200, 400)).days
        #expect(days[at(1, 0)] == DiskLog.Day(written: 300, swap: 100))
        #expect(days[at(2, 0)] == DiskLog.Day(written: 900, swap: 300))
    }

    @Test func longGapsAreAverages() {
        let days = log(sample(1, 0, 0, 0), sample(4, 0, 300, 0)).days
        #expect(days.count == 3)
        #expect(days[at(2, 0)] == DiskLog.Day(written: 100, swap: 0, isEstimate: true))
    }

    @Test func restartCountsOnlyTheNewSwap() {
        let day = log(sample(1, 9, 1000, 900), sample(1, 12, 1500, 200, boot: "b")).days[at(1, 0)]
        #expect(day == DiskLog.Day(written: 500, swap: 200))
    }

    @Test func recentLeavesUnknownDaysEmpty() {
        let recent = log(sample(3, 9, 0, 0), sample(3, 10, 50, 0)).recent(3, until: at(4, 12), calendar: calendar)
        #expect(recent.map(\.date) == [at(2, 0), at(3, 0), at(4, 0)])
        #expect(recent.map { $0.day?.written } == [nil, 50, nil])
    }

    @Test func survivesSaving() throws {
        let log = log(sample(1, 9, 0, 0), sample(2, 9, 500, 50))
        #expect(try JSONDecoder().decode(DiskLog.self, from: JSONEncoder().encode(log)) == log)
    }

    @Test func readsTheHealthLog() throws {
        var bytes = [UInt8](repeating: 0, count: 512)
        bytes[1] = 0x33; bytes[2] = 0x01  // 307 K
        bytes[3] = 100
        bytes[5] = 7
        bytes[48] = 0x02; bytes[49] = 0x01  // 258 units
        let health = try #require(SSDHealth(log: bytes))
        #expect(health.temperature == 34)
        #expect(health.sparePercent == 100)
        #expect(health.healthFraction == 0.93)
        #expect(health.bytesWritten == 258 * 512_000)
    }

    @Test func helpersCountAsTheirApp() {
        #expect(AppDiskReader.appName(path: "/Applications/Google Chrome.app/Contents/Frameworks/X.framework/Helpers/Google Chrome Helper.app/Contents/MacOS/Google Chrome Helper") == "Google Chrome")
        #expect(AppDiskReader.appName(path: "/usr/sbin/cfprefsd") == "cfprefsd")
    }
}

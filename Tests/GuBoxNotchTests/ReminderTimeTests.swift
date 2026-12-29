import Foundation
import Testing
@testable import GuBoxNotch

struct ReminderTimeTests {
    private let calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Makassar")!
        return calendar
    }()

    private func date(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }

    @Test func times() {
        let now = date(29, 14, 20), chosen = date(31, 8)
        func due(_ time: ReminderTime, at now: Date) -> Date? { time.date(chosen: chosen, now: now, calendar: calendar) }
        #expect(due(.none, at: now) == nil)
        #expect(due(.hour, at: now) == date(29, 15, 20))
        #expect(due(.evening, at: now) == date(29, 18))
        #expect(due(.tomorrow, at: now) == date(30, 9))
        #expect(due(.week, at: date(22, 23)) == date(29, 9))
        #expect(due(.chosen, at: now) == chosen)
    }
}

import EventKit
import Testing
@testable import GuBoxNotch

struct ReminderListTests {
    /// EventKit hands the reminders over away from the main thread.
    @Test func sortsOffTheMainThread() async {
        let titles = await withCheckedContinuation { done in
            DispatchQueue.global().async {
                let store = EKEventStore()
                let reminders = (0..<40).map { index in
                    let reminder = EKReminder(eventStore: store)
                    reminder.title = "\(index)"
                    // The last ones first, and one without a date.
                    if index > 0 {
                        reminder.dueDateComponents = Calendar.current.dateComponents([.calendar, .year, .month, .day],
                                                                                     from: Date(timeIntervalSince1970: Double(40 - index) * 86_400))
                    }
                    return reminder
                }
                let list = RemindersContent.sorted(reminders)
                done.resume(returning: list.map { $0.title ?? "" })
            }
        }
        #expect(titles.count == 30)
        #expect(titles.first == "39" && titles.last == "10")
    }
}

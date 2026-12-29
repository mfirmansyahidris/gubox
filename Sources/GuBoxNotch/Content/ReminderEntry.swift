import AppKit
import GuBoxKit

/// When a new reminder is due.
enum ReminderTime: CaseIterable {
    case none, hour, evening, tomorrow, week, chosen

    var title: String {
        switch self {
        case .none: L10n.Island.reminderNoDate
        case .hour: L10n.Island.reminderHour
        case .evening: L10n.Island.reminderEvening
        case .tomorrow: L10n.Island.reminderTomorrow
        case .week: L10n.Island.reminderWeek
        case .chosen: L10n.Island.reminderChoose
        }
    }

    /// Nil without a date.
    func date(chosen: Date, now: Date = Date(), calendar: Calendar = .current) -> Date? {
        func at(_ hour: Int, daysFromNow days: Int) -> Date? {
            calendar.date(byAdding: .day, value: days, to: now)
                .flatMap { calendar.date(bySettingHour: hour, minute: 0, second: 0, of: $0) }
        }
        switch self {
        case .none: return nil
        case .hour: return now.addingTimeInterval(3600)
        case .evening: return at(18, daysFromNow: 0)
        case .tomorrow: return at(9, daysFromNow: 1)
        case .week: return at(9, daysFromNow: 7)
        case .chosen: return chosen
        }
    }
}

/// The field for a new reminder, with the time it is due. Return adds it, as does the plus.
@MainActor
final class ReminderEntry: NSView, NSMenuDelegate {
    /// Saves the reminder; false keeps the text for another try.
    var onAdd: ((_ title: String, _ due: Date?) -> Bool)?
    let field = NSTextField()
    private let times = NSPopUpButton(frame: .zero, pullsDown: false)
    private let picker = ReturnDatePicker()

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 8
        layer?.backgroundColor = IslandUI.tile.cgColor

        let plus = NSButton(image: NSImage(systemSymbolName: "plus", accessibilityDescription: L10n.Island.reminderNew)!,
                            target: self, action: #selector(add))
        plus.isBordered = false
        plus.contentTintColor = IslandUI.secondary
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = .systemFont(ofSize: 12.5)
        field.textColor = .white
        field.placeholderAttributedString = NSAttributedString(string: L10n.Island.reminderNew, attributes: [
            .foregroundColor: IslandUI.secondary, .font: NSFont.systemFont(ofSize: 12.5)
        ])
        field.cell?.isScrollable = true
        field.cell?.wraps = false
        field.cell?.sendsActionOnEndEditing = false
        field.target = self
        field.action = #selector(add)
        field.setAccessibilityLabel(L10n.Island.reminderNew)

        times.controlSize = .small
        times.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        for time in ReminderTime.allCases { times.addItem(withTitle: time.title) }
        times.menu?.delegate = self
        times.target = self
        times.action = #selector(timePicked)
        times.setAccessibilityLabel(L10n.Island.reminderWhen)

        picker.datePickerStyle = .textFieldAndStepper
        picker.datePickerElements = [.yearMonthDay, .hourMinute]
        picker.controlSize = .small
        picker.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        picker.isHidden = true
        picker.onReturn = { [weak self] in self?.add() }
        picker.setAccessibilityLabel(L10n.Island.reminderWhen)

        let row = NSStackView(views: [plus, field, picker, times])
        row.spacing = 8
        row.edgeInsets = NSEdgeInsets(top: 0, left: 10, bottom: 0, right: 8)
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        // Its own width cuts off "AM" and "PM".
        picker.widthAnchor.constraint(equalToConstant: picker.intrinsicContentSize.width + 24).isActive = true
        for view in [plus, picker, times] { view.setContentHuggingPriority(.required, for: .horizontal) }
        IslandUI.pin(row, in: self)
        translatesAutoresizingMaskIntoConstraints = false
        heightAnchor.constraint(equalToConstant: 34).isActive = true
    }

    required init?(coder: NSCoder) { nil }

    private var time: ReminderTime { ReminderTime.allCases[max(times.indexOfSelectedItem, 0)] }

    /// "This evening" is only there until the evening.
    func menuNeedsUpdate(_ menu: NSMenu) {
        for (time, item) in zip(ReminderTime.allCases, menu.items) where time == .evening {
            item.isHidden = time.date(chosen: Date()).map { $0 <= Date() } ?? false
        }
    }

    @objc private func timePicked() {
        if time == .chosen, picker.isHidden {
            picker.minDate = Date()
            // The next full hour.
            picker.dateValue = Calendar.current.nextDate(after: Date(), matching: DateComponents(minute: 0), matchingPolicy: .nextTime) ?? Date()
        }
        picker.isHidden = time != .chosen
        window?.makeFirstResponder(field)
    }

    @objc private func add() {
        let title = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return _ = window?.makeFirstResponder(field) }
        guard onAdd?(title, time.date(chosen: picker.dateValue)) == true else { return }
        field.stringValue = ""
        times.selectItem(at: 0)
        picker.isHidden = true
        // Ready for the next one.
        window?.makeFirstResponder(field)
    }
}

/// Return does what it does in the text field beside it.
private final class ReturnDatePicker: NSDatePicker {
    var onReturn: (() -> Void)?

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 36 || event.keyCode == 76 { onReturn?() } else { super.keyDown(with: event) }
    }
}

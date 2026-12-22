import AppKit
import EventKit
import LookoutKit

/// A tab that shows nothing until macOS grants a permission. Until then it explains what
/// it needs and asks only when the button is pressed, never by itself.
@MainActor
class PermissionContent: NSObject, IslandContent {
    let view = NSView()
    let body = NSView()
    private var message: NSView?
    let kind: IslandTabKind

    init(kind: IslandTabKind) {
        self.kind = kind
        super.init()
        let caption = IslandUI.label(kind.caption, size: 11, color: IslandUI.secondary)
        view.addSubview(caption)
        body.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(body)
        NSLayoutConstraint.activate([
            caption.topAnchor.constraint(equalTo: view.topAnchor),
            caption.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            caption.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor),
            body.topAnchor.constraint(equalTo: caption.bottomAnchor, constant: 6),
            body.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            body.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            body.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
    }

    /// Shows a centred message in the body, replacing what was there.
    func showMessage(symbol: String, text: String, button: NSButton? = nil) {
        clearBody()
        let placeholder = IslandUI.placeholder(symbol: symbol, text: text, button: button)
        IslandUI.pin(placeholder, in: body)
        message = placeholder
    }

    func clearBody() {
        body.subviews.forEach { $0.removeFromSuperview() }
        message = nil
    }

    func askButton() -> NSButton {
        IslandUI.textButton(L10n.Island.allowAccess, target: self, action: #selector(askPermission))
    }

    func deniedButton() -> NSButton {
        IslandUI.textButton(L10n.Island.openSettings, target: self, action: #selector(openSettings))
    }

    func showAsk() {
        showMessage(symbol: "lock", text: L10n.Island.needsPermission(kind.permission?.title ?? ""), button: askButton())
    }

    func showDenied() {
        showMessage(symbol: "lock.slash", text: L10n.Island.accessDenied, button: deniedButton())
    }

    // Defined here so the subclasses' versions are the ones IslandContent calls.
    func willShow() {}
    func didHide() {}
    @objc func askPermission() {}
    @objc func openSettings() {}
}

/// A row with a title, a detail line and an optional button on the right.
@MainActor
private func detailRow(title: String, detail: String, tint: NSColor? = nil, button: NSButton? = nil) -> IslandRow {
    let row = IslandRow()
    let titleLabel = IslandUI.label(title, size: 12.5, weight: .medium)
    let detailLabel = IslandUI.label(detail, size: 11, color: IslandUI.secondary)
    let text = NSStackView(views: [titleLabel, detailLabel])
    text.orientation = .vertical
    text.alignment = .leading
    text.spacing = 1
    text.translatesAutoresizingMaskIntoConstraints = false
    row.addSubview(text)
    var constraints = [
        row.heightAnchor.constraint(equalToConstant: 40),
        text.centerYAnchor.constraint(equalTo: row.centerYAnchor),
        text.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: tint == nil ? 10 : 18)
    ]
    if let tint {
        let bar = NSView()
        bar.wantsLayer = true
        bar.layer?.backgroundColor = tint.cgColor
        bar.layer?.cornerRadius = 1.5
        bar.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(bar)
        constraints += [
            bar.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 8),
            bar.widthAnchor.constraint(equalToConstant: 3),
            bar.topAnchor.constraint(equalTo: row.topAnchor, constant: 8),
            bar.bottomAnchor.constraint(equalTo: row.bottomAnchor, constant: -8)
        ]
    }
    if let button {
        row.addSubview(button)
        constraints += [
            button.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: -10),
            button.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            text.trailingAnchor.constraint(lessThanOrEqualTo: button.leadingAnchor, constant: -8)
        ]
    } else {
        constraints.append(text.trailingAnchor.constraint(lessThanOrEqualTo: row.trailingAnchor, constant: -10))
    }
    NSLayoutConstraint.activate(constraints)
    return row
}

// MARK: - Today (Calendar)

/// The rest of today's events. Online meetings get a Join button.
@MainActor
final class AgendaContent: PermissionContent {
    private let store = EKEventStore()
    private var meetingLinks: [ObjectIdentifier: URL] = [:]

    init() { super.init(kind: .agenda) }

    override func willShow() {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess: load()
        case .notDetermined: showAsk()
        default: showDenied()
        }
    }

    override func askPermission() {
        store.requestFullAccessToEvents { [weak self] _, _ in
            DispatchQueue.main.async { self?.willShow() }
        }
    }

    override func openSettings() { IslandUI.openPrivacySettings("Privacy_Calendars") }

    private func load() {
        let now = Date()
        let end = Calendar.current.startOfDay(for: now).addingTimeInterval(86_400)
        let predicate = store.predicateForEvents(withStart: Calendar.current.startOfDay(for: now), end: end, calendars: nil)
        let events = store.events(matching: predicate)
            .filter { $0.isAllDay || $0.endDate > now }
            .sorted { ($0.isAllDay ? 0 : 1, $0.startDate) < ($1.isAllDay ? 0 : 1, $1.startDate) }
        guard !events.isEmpty else {
            showMessage(symbol: "calendar", text: L10n.Island.agendaEmpty)
            return
        }
        clearBody()
        let (scroll, stack) = IslandUI.scrollingList()
        IslandUI.pin(scroll, in: body)
        meetingLinks = [:]
        for event in events.prefix(20) {
            let time = event.isAllDay ? L10n.Island.allDay : "\(event.startDate.shortTime) – \(event.endDate.shortTime)"
            var button: NSButton?
            if let link = Self.meetingLink(in: event) {
                let join = IslandUI.textButton(L10n.Island.join, target: self, action: #selector(join(_:)))
                meetingLinks[ObjectIdentifier(join)] = link
                button = join
            }
            let tint = event.calendar.map { NSColor(cgColor: $0.cgColor) ?? IslandUI.accent } ?? IslandUI.accent
            let row = detailRow(title: event.title ?? "", detail: time, tint: tint, button: button)
            row.onClick = { [weak self] in self?.openCalendar(at: event) }
            stack.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
    }

    @objc private func join(_ sender: NSButton) {
        if let url = meetingLinks[ObjectIdentifier(sender)] { NSWorkspace.shared.open(url) }
    }

    private func openCalendar(at event: EKEvent) {
        let seconds = Int(event.startDate.timeIntervalSinceReferenceDate)
        if let url = URL(string: "ical://ekevent/\(event.calendarItemIdentifier)?method=show&options=more"),
           NSWorkspace.shared.urlForApplication(toOpen: url) != nil, seconds > 0 {
            NSWorkspace.shared.open(url)
        } else if let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.iCal") {
            NSWorkspace.shared.open(app)
        }
    }

    /// A Zoom, Meet, Teams or Webex link in the event's URL, location or notes.
    private static func meetingLink(in event: EKEvent) -> URL? {
        let hosts = ["zoom.us", "meet.google.com", "teams.microsoft.com", "teams.live.com", "webex.com", "facetime.apple.com"]
        let texts = [event.url?.absoluteString, event.location, event.notes].compactMap { $0 }
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return nil }
        for text in texts {
            for match in detector.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                if let url = match.url, let host = url.host?.lowercased(), hosts.contains(where: { host.hasSuffix($0) }) {
                    return url
                }
            }
        }
        return nil
    }
}

// MARK: - Reminders

/// Reminders that are not done, soonest first; the circle marks one done.
@MainActor
final class RemindersContent: PermissionContent {
    private let store = EKEventStore()
    private var reminders: [ObjectIdentifier: EKReminder] = [:]

    init() { super.init(kind: .reminders) }

    override func willShow() {
        switch EKEventStore.authorizationStatus(for: .reminder) {
        case .fullAccess: load()
        case .notDetermined: showAsk()
        default: showDenied()
        }
    }

    override func askPermission() {
        store.requestFullAccessToReminders { [weak self] _, _ in
            DispatchQueue.main.async { self?.willShow() }
        }
    }

    override func openSettings() { IslandUI.openPrivacySettings("Privacy_Reminders") }

    private func load() {
        let predicate = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: nil)
        store.fetchReminders(matching: predicate) { [weak self] found in
            let sorted = (found ?? []).sorted {
                ($0.dueDateComponents?.date ?? .distantFuture) < ($1.dueDateComponents?.date ?? .distantFuture)
            }
            nonisolated(unsafe) let list = Array(sorted.prefix(30))
            DispatchQueue.main.async { self?.show(list) }
        }
    }

    private func show(_ list: [EKReminder]) {
        guard !list.isEmpty else {
            showMessage(symbol: "checklist", text: L10n.Island.remindersEmpty)
            return
        }
        clearBody()
        let (scroll, stack) = IslandUI.scrollingList()
        IslandUI.pin(scroll, in: body)
        reminders = [:]
        for reminder in list {
            let done = NSButton(image: NSImage(systemSymbolName: "circle", accessibilityDescription: nil)!,
                                target: self, action: #selector(complete(_:)))
            done.isBordered = false
            done.contentTintColor = IslandUI.secondary
            done.translatesAutoresizingMaskIntoConstraints = false
            reminders[ObjectIdentifier(done)] = reminder
            let detail = reminder.dueDateComponents?.date.map { $0.formatted(date: .abbreviated, time: .shortened) }
                ?? reminder.calendar?.title ?? ""
            let row = detailRow(title: reminder.title ?? "", detail: detail, button: done)
            stack.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
    }

    @objc private func complete(_ sender: NSButton) {
        guard let reminder = reminders[ObjectIdentifier(sender)] else { return }
        reminder.isCompleted = true
        try? store.save(reminder, commit: true)
        sender.image = NSImage(systemSymbolName: "checkmark.circle.fill", accessibilityDescription: nil)
        sender.contentTintColor = IslandUI.accent
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in self?.load() }
    }
}

// MARK: - Now playing

/// What Music or Spotify is playing, with previous, play/pause and next. Only an app that
/// is already running is asked, so nothing is ever launched; macOS asks once whether
/// Lookout Island may control it.
@MainActor
final class NowPlayingContent: PermissionContent {
    private static let players = [("com.spotify.client", "Spotify"), ("com.apple.Music", "Music")]
    private static let askedKey = "island.nowPlaying.asked"
    private var timer: Timer?
    private let title = IslandUI.label("", size: 15, weight: .semibold)
    private let artist = IslandUI.label("", size: 12, color: IslandUI.secondary)
    private let playButton = NSButton()
    private var player: String?
    private var controls: NSView?

    init() { super.init(kind: .nowPlaying) }

    override func willShow() {
        guard UserDefaults.standard.bool(forKey: Self.askedKey) else {
            showAsk()
            return
        }
        refresh()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { _ in
            MainActor.assumeIsolated { [weak self] in self?.refresh() }
        }
        timer?.tolerance = 0.5
    }

    override func didHide() {
        timer?.invalidate()
        timer = nil
    }

    override func askPermission() {
        UserDefaults.standard.set(true, forKey: Self.askedKey)
        willShow()
    }

    override func openSettings() { IslandUI.openPrivacySettings("Privacy_Automation") }

    private var runningPlayer: String? {
        Self.players.first { id, _ in !NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty }?.1
    }

    private func refresh() {
        guard let player = runningPlayer else {
            self.player = nil
            showMessage(symbol: "music.note", text: L10n.Island.nowPlayingNothing)
            return
        }
        let script = """
        tell application "\(player)"
            if player state is stopped then return ""
            return (name of current track) & "\\n" & (artist of current track) & "\\n" & (player state as text)
        end tell
        """
        var error: NSDictionary?
        let result = NSAppleScript(source: script)?.executeAndReturnError(&error)
        if let error, (error[NSAppleScript.errorNumber] as? Int) == -1743 {
            self.player = nil
            showDenied()
            return
        }
        let parts = (result?.stringValue ?? "").components(separatedBy: "\n")
        guard parts.count >= 3, !parts[0].isEmpty else {
            self.player = nil
            showMessage(symbol: "music.note", text: L10n.Island.nowPlayingNothing)
            return
        }
        if self.player != player || controls == nil { buildControls() }
        self.player = player
        title.stringValue = parts[0]
        artist.stringValue = "\(parts[1]) · \(player)"
        let playing = parts[2].contains("playing")
        playButton.image = NSImage(systemSymbolName: playing ? "pause.fill" : "play.fill", accessibilityDescription: L10n.Island.playPause)?
            .withSymbolConfiguration(.init(pointSize: 18, weight: .medium))
    }

    private func buildControls() {
        clearBody()
        func control(_ symbol: String, _ label: String, _ action: Selector, button: NSButton = NSButton()) -> NSButton {
            button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)?
                .withSymbolConfiguration(.init(pointSize: 18, weight: .medium))
            button.isBordered = false
            button.target = self
            button.action = action
            button.contentTintColor = IslandUI.primary
            button.toolTip = label
            button.widthAnchor.constraint(equalToConstant: 40).isActive = true
            return button
        }
        let buttons = NSStackView(views: [
            control("backward.fill", L10n.Island.previous, #selector(previous)),
            control("play.fill", L10n.Island.playPause, #selector(playPause), button: playButton),
            control("forward.fill", L10n.Island.next, #selector(next))
        ])
        buttons.spacing = 18
        let stack = NSStackView(views: [title, artist, buttons])
        stack.orientation = .vertical
        stack.spacing = 6
        stack.setCustomSpacing(14, after: artist)
        stack.translatesAutoresizingMaskIntoConstraints = false
        body.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: body.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: body.centerYAnchor),
            stack.widthAnchor.constraint(lessThanOrEqualTo: body.widthAnchor, constant: -24)
        ])
        controls = stack
    }

    override func clearBody() {
        super.clearBody()
        controls = nil
    }

    private func send(_ command: String) {
        guard let player else { return }
        NSAppleScript(source: "tell application \"\(player)\" to \(command)")?.executeAndReturnError(nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in self?.refresh() }
    }

    @objc private func previous() { send("previous track") }
    @objc private func playPause() { send("playpause") }
    @objc private func next() { send("next track") }
}

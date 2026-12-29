import AppKit
import AVFoundation
import EventKit
import GuBoxKit

/// A tab that shows nothing until macOS grants a permission. Until then it explains what
/// it needs and asks only when the button is pressed, never by itself.
@MainActor
class PermissionContent: NSObject, IslandContent {
    let view = NSView()
    let body = NSView()
    private var message: NSView?
    let kind: IslandTabKind

    /// `caption`: the feature's title above the body.
    init(kind: IslandTabKind, caption showsCaption: Bool = true) {
        self.kind = kind
        super.init()
        body.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(body)
        var constraints = [
            body.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            body.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            body.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ]
        if showsCaption {
            let header = tabHeader(kind.title, button: nil)
            view.addSubview(header)
            constraints += [
                header.topAnchor.constraint(equalTo: view.topAnchor),
                header.leadingAnchor.constraint(equalTo: view.leadingAnchor),
                header.trailingAnchor.constraint(equalTo: view.trailingAnchor),
                body.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 6)
            ]
        } else {
            constraints.append(body.topAnchor.constraint(equalTo: view.topAnchor))
        }
        NSLayoutConstraint.activate(constraints)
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
    var firstResponder: NSResponder? { nil }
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
    private let entry = ReminderEntry()
    /// Below the entry: the reminders, or a message.
    private let list = NSView()
    /// Why the last one was not saved.
    private let problem = IslandUI.label(L10n.Island.reminderFailed, size: 11, color: .systemOrange)
    /// Just added: it shows even in a long list, and lights up.
    private var added: String?

    init() {
        super.init(kind: .reminders)
        entry.onAdd = { [weak self] title, due in self?.add(title, due: due) ?? false }
    }

    /// The field, once there may be one.
    override var firstResponder: NSResponder? { entry.superview == nil ? nil : entry.field }

    override func willShow() {
        switch EKEventStore.authorizationStatus(for: .reminder) {
        case .fullAccess:
            showEntry()
            load()
        case .notDetermined: showAsk()
        default: showDenied()
        }
    }

    override func askPermission() {
        store.requestFullAccessToReminders { @Sendable [weak self] _, _ in
            DispatchQueue.main.async { self?.willShow() }
        }
    }

    override func openSettings() { IslandUI.openPrivacySettings("Privacy_Reminders") }

    private func showEntry() {
        guard entry.superview == nil else { return }
        clearBody()
        problem.isHidden = true
        let stack = NSStackView(views: [entry, problem, list])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 6
        list.setContentHuggingPriority(.defaultLow, for: .vertical)
        IslandUI.pin(stack, in: body)
        for view in [entry, list] { view.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true }
    }

    /// Into the list that the Reminders app uses for new ones. macOS tells the user when it is due.
    private func add(_ title: String, due: Date?) -> Bool {
        let reminder = EKReminder(eventStore: store)
        reminder.title = title
        reminder.calendar = store.defaultCalendarForNewReminders()
        if let due {
            reminder.dueDateComponents = Calendar.current.dateComponents([.calendar, .timeZone, .year, .month, .day, .hour, .minute], from: due)
            // On the minute, as the due date has no seconds.
            reminder.addAlarm(EKAlarm(absoluteDate: reminder.dueDateComponents?.date ?? due))
        }
        let isSaved = reminder.calendar != nil && (try? store.save(reminder, commit: true)) != nil
        problem.isHidden = isSaved
        guard isSaved else { return false }
        added = reminder.calendarItemIdentifier
        load()
        return true
    }

    private func load() {
        let predicate = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: nil)
        let added = added
        // EventKit calls this on a queue of its own.
        store.fetchReminders(matching: predicate) { @Sendable [weak self] found in
            nonisolated(unsafe) let list = Self.sorted(found ?? [], keeping: added)
            DispatchQueue.main.async { self?.show(list) }
        }
    }

    /// The first 30 by due date, and the one just added wherever it comes.
    nonisolated static func sorted(_ found: [EKReminder], keeping added: String?) -> [EKReminder] {
        let sorted = found.sorted {
            ($0.dueDateComponents?.date ?? .distantFuture) < ($1.dueDateComponents?.date ?? .distantFuture)
        }
        return sorted.prefix(30) + sorted.dropFirst(30).filter { $0.calendarItemIdentifier == added }
    }

    private func show(_ found: [EKReminder]) {
        guard entry.superview != nil else { return }
        list.subviews.forEach { $0.removeFromSuperview() }
        reminders = [:]
        guard !found.isEmpty else {
            IslandUI.pin(IslandUI.placeholder(symbol: "checklist", text: L10n.Island.remindersEmpty), in: list)
            return
        }
        let (scroll, stack) = IslandUI.scrollingList()
        IslandUI.pin(scroll, in: list)
        var new: IslandRow?
        for reminder in found {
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
            if reminder.calendarItemIdentifier == added { new = row }
        }
        added = nil
        if let new {
            view.layoutSubtreeIfNeeded()
            new.scrollToVisible(new.bounds)
            new.flash()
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
/// guBOX Notch may control it.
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

// MARK: - Mirror

/// The camera as a mirror. The camera runs only while the tab shows.
@MainActor
final class MirrorContent: PermissionContent {
    private var session: AVCaptureSession?
    private let preview = CameraPreview()
    /// Stretches the picture past the tab's margins to the island's sides and bottom.
    private let edges = EdgeFill()
    private let picker = NSPopUpButton(frame: .zero, pullsDown: false)
    private let queue = DispatchQueue(label: "gubox.notch.mirror")
    private var showing = false
    /// The chosen camera's unique ID; empty for the Mac's own.
    var camera = "" {
        didSet {
            guard camera != oldValue, showing else { return }
            stop()
            willShow()
        }
    }

    init() {
        super.init(kind: .mirror, caption: false)
        picker.controlSize = .small
        picker.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        picker.target = self
        picker.action = #selector(pickCamera)
        picker.translatesAutoresizingMaskIntoConstraints = false
    }

    /// Every camera: the Mac's own, external, iPhone and virtual ones.
    private var cameras: [AVCaptureDevice] {
        AVCaptureDevice.DiscoverySession(deviceTypes: [.builtInWideAngleCamera, .external, .continuityCamera],
                                         mediaType: .video, position: .unspecified).devices
    }

    /// The camera list over the picture, the one showing ticked.
    private func fillPicker(showing current: AVCaptureDevice) {
        picker.removeAllItems()
        for camera in cameras {
            picker.addItem(withTitle: camera.localizedName)
            picker.lastItem?.representedObject = camera.uniqueID
            if camera.uniqueID == current.uniqueID { picker.select(picker.lastItem) }
        }
        picker.sizeToFit()
    }

    @objc private func pickCamera() {
        guard let id = picker.selectedItem?.representedObject as? String else { return }
        // The Mac's own camera is the default: saved as empty.
        let builtIn = cameras.first { $0.deviceType == .builtInWideAngleCamera }?.uniqueID
        let saved = id == builtIn ? "" : id
        camera = saved
        IslandSettings.saveMirrorCamera(saved)
    }

    override func willShow() {
        showing = true
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: start()
        case .notDetermined: showAsk()
        default: showDenied()
        }
    }

    override func didHide() {
        showing = false
        stop()
    }

    override func askPermission() {
        AVCaptureDevice.requestAccess(for: .video) { _ in
            DispatchQueue.main.async { [weak self] in
                guard let self, self.showing else { return }
                self.willShow()
            }
        }
    }

    override func openSettings() { IslandUI.openPrivacySettings("Privacy_Camera") }

    /// The chosen camera if it is there, else the Mac's own, else any.
    private var device: AVCaptureDevice? {
        if !camera.isEmpty, let chosen = AVCaptureDevice(uniqueID: camera) { return chosen }
        let builtIn = AVCaptureDevice.DiscoverySession(deviceTypes: [.builtInWideAngleCamera],
                                                       mediaType: .video, position: .unspecified).devices.first
        return builtIn ?? AVCaptureDevice.default(for: .video)
    }

    private func start() {
        guard session == nil else { return }
        guard let device, let input = try? AVCaptureDeviceInput(device: device) else {
            showMessage(symbol: "video.slash", text: L10n.Island.mirrorNoCamera)
            return
        }
        let session = AVCaptureSession()
        if session.canSetSessionPreset(.high) { session.sessionPreset = .high }
        guard session.canAddInput(input) else {
            showMessage(symbol: "video.slash", text: L10n.Island.mirrorNoCamera)
            return
        }
        session.addInput(input)

        clearBody()
        IslandUI.pin(edges, in: body)
        edges.fill = preview
        fillPicker(showing: device)
        edges.corner = picker
        preview.show(session)
        self.session = session
        nonisolated(unsafe) let running = session
        queue.async { running.startRunning() }
    }

    private func stop() {
        guard let session else { return }
        self.session = nil
        preview.show(nil)
        nonisolated(unsafe) let stopping = session
        queue.async { stopping.stopRunning() }
    }
}

/// The camera's picture, mirrored, filling the view with rounded corners.
@MainActor
final class CameraPreview: NSView {
    private var layerShowing: AVCaptureVideoPreviewLayer?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = true
        layer?.backgroundColor = NSColor.black.cgColor
    }

    required init?(coder: NSCoder) { nil }

    func show(_ session: AVCaptureSession?) {
        layerShowing?.removeFromSuperlayer()
        layerShowing = nil
        guard let session else { return }
        let picture = AVCaptureVideoPreviewLayer(session: session)
        picture.videoGravity = .resizeAspectFill
        if let connection = picture.connection, connection.isVideoMirroringSupported {
            connection.automaticallyAdjustsVideoMirroring = false
            connection.isVideoMirrored = true
        }
        picture.frame = bounds
        layer?.addSublayer(picture)
        layerShowing = picture
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layerShowing?.frame = bounds
        CATransaction.commit()
    }
}

/// Holds a view that reaches the open island's left, right and bottom edges and up to the
/// bar of tab icons, past the margins of the tab around it; and a control in that view's
/// bottom right corner.
@MainActor
final class EdgeFill: NSView {
    var fill: NSView? {
        didSet {
            oldValue?.removeFromSuperview()
            if let fill { addSubview(fill) }
            needsLayout = true
        }
    }

    var corner: NSView? {
        didSet {
            oldValue?.removeFromSuperview()
            if let corner {
                corner.translatesAutoresizingMaskIntoConstraints = true
                addSubview(corner)
            }
            needsLayout = true
        }
    }

    override var isFlipped: Bool { false }

    override func layout() {
        super.layout()
        guard let fill else { return }
        var rect = bounds
        if let island = island {
            let edges = convert(island.bounds, from: island)
            // Up to the bottom of the tab icons' bar, else to the top of the tab.
            let bar = island.subviews.first { $0 is TabIconBand }
            let top = bar.map { convert(NSPoint(x: 0, y: $0.frame.minY), from: island).y } ?? bounds.maxY
            rect = NSRect(x: edges.minX, y: edges.minY, width: edges.width, height: top - edges.minY)
        }
        fill.frame = rect
        if let corner {
            let size = corner.fittingSize
            corner.frame = NSRect(x: rect.maxX - size.width - 14, y: rect.minY + 14, width: size.width, height: size.height)
        }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        needsLayout = true
    }

    /// The view spanning the open island.
    private var island: NSView? {
        var view = superview
        while let current = view {
            if current.identifier == IslandUI.islandBodyID { return current }
            view = current.superview
        }
        return nil
    }
}

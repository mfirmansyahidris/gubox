import AppKit
import AVFoundation
import GuBoxCore
import GuBoxKit

/// The Features tab: round buttons spread evenly across the island, one per feature
/// placed in it. A button opens its feature in a circle that grows out of it: the
/// controls of a quick action, or a whole tab's view (the note, the shelf…). Back shrinks
/// it into the button again. The clock opens the Clock app, and Present its tools.
@MainActor
final class FeaturesContent: NSObject, IslandContent {
    private let grid = FeaturesView()
    var view: NSView { grid }
    private let actions: IslandActions
    /// A tab's view for a feature that is not a quick action, made and kept by the island.
    private let contentFor: (IslandTabKind) -> IslandContent
    private var buttons: [FeatureButton] = []
    private let panel = NSView()
    private let panelMask = CAShapeLayer()
    private(set) var openKind: IslandTabKind?
    private var openCenter = CGPoint.zero
    private var controls: ActionControls?
    private var embedded: IslandContent?
    /// A feature's panel opening (its kind) or closing (nil): a tab inside needs the full
    /// island, the buttons and quick actions only their own room. Calls back as soon as
    /// the island's room is in place, so the circle grows along with the island.
    var onPanel: ((IslandTabKind?, @escaping @MainActor () -> Void) -> Void)?

    init(actions: IslandActions, kinds: [IslandTabKind], columns: Int, background: NSColor,
         contentFor: @escaping (IslandTabKind) -> IslandContent) {
        self.actions = actions
        self.contentFor = contentFor
        super.init()
        grid.columns = columns
        buttons = kinds.map { kind in
            let button = FeatureButton(kind: kind)
            button.onPress = { [weak self] in self?.press($0) }
            view.addSubview(button)
            return button
        }
        grid.buttons = buttons

        panel.wantsLayer = true
        panel.layer?.backgroundColor = background.cgColor
        panel.layer?.mask = panelMask
        panel.isHidden = true
        panel.autoresizingMask = [.width, .height]
        view.addSubview(panel)
        refresh()
    }

    var firstResponder: NSResponder? { embedded?.firstResponder }

    /// The feature open when the island last closed, or nil after Back: it opens again
    /// with the Features tab.
    private static let lastKey = "island.features.last"
    /// The features that open again; the others (keep awake, the shelf…) start from the buttons.
    private static let remembered: Set<IslandTabKind> = [.agenda, .note, .reminders, .timer, .stopwatch, .screenshots]
    private var lastOpened: IslandTabKind? {
        get { UserDefaults.standard.string(forKey: Self.lastKey).flatMap(IslandTabKind.init(rawValue:)) }
        set { UserDefaults.standard.set(newValue?.rawValue, forKey: Self.lastKey) }
    }

    func willShow() {
        embedded?.willShow()
        // After the tab is in place and sized; a feature opened meanwhile (a file dropped
        // for the shelf) wins.
        guard openKind == nil, let last = lastOpened, Self.remembered.contains(last) else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self, self.openKind == nil, self.view.window != nil else { return }
            self.open(last)
        }
    }

    func didHide() { closePanel(animated: false) }

    // MARK: Buttons

    func refresh() {
        for button in buttons {
            button.status = ActionControls.status(for: button.kind, actions: actions)
        }
        controls?.refresh()
    }

    private func press(_ button: FeatureButton) {
        guard openKind == nil else { return }
        if button.kind == .clock {
            ActionControls.openClock()
            return
        }
        if button.kind == .present {
            ActionControls.onPresent?()
            return
        }
        openPanel(for: button)
    }

    /// Opens a feature's panel, as if its button were pressed.
    func open(_ kind: IslandTabKind) {
        guard openKind != kind, let button = buttons.first(where: { $0.kind == kind }) else { return }
        if openKind != nil { closePanel(animated: false) }
        view.layoutSubtreeIfNeeded()
        openPanel(for: button)
    }

    // MARK: The panel that grows out of a button

    /// The island takes the size the feature needs while the circle grows out of its button.
    private func openPanel(for button: FeatureButton) {
        let kind = button.kind
        openKind = kind
        lastOpened = Self.remembered.contains(kind) ? kind : nil
        let grow: @MainActor () -> Void = { [weak self] in
            guard let self, self.openKind == kind else { return }
            self.view.layoutSubtreeIfNeeded()
            self.openCenter = self.view.convert(button.circleCenter, from: button)
            self.panel.frame = self.view.bounds
            self.panelMask.frame = self.panel.bounds
            self.panelMask.path = self.circle(FeatureButton.diameter / 2)
            self.buildPanel(kind)
            self.panel.isHidden = false
            self.animateMask(from: FeatureButton.diameter / 2, to: self.coveringRadius) { [weak self] in
                // Clicks and the pointer go through the masked panel to the buttons under it.
                guard let self, self.openKind == kind else { return }
                self.buttons.forEach { $0.isHidden = true }
            }
        }
        if let onPanel { onPanel(kind, grow) } else { grow() }
    }

    /// The circle shrinks back into its button while the island goes back to the buttons' size.
    private func closePanel(animated: Bool) {
        guard openKind != nil else { return }
        openKind = nil
        buttons.forEach { $0.isHidden = false }
        onPanel?(nil, {})
        embedded?.didHide()
        let leaving = embedded
        embedded = nil
        controls = nil
        let finish = { [weak self] in
            guard let self, self.openKind == nil else { return }
            self.panel.isHidden = true
            leaving?.view.removeFromSuperview()
        }
        guard animated else { finish(); return }
        animateMask(from: coveringRadius, to: FeatureButton.diameter / 2) { finish() }
        view.window?.makeFirstResponder(view.window?.contentView)
    }

    private var coveringRadius: CGFloat {
        // A little past the view: content such as Mirror reaches the island's edges.
        let area = view.bounds.insetBy(dx: -40, dy: -40)
        let corners = [CGPoint(x: area.minX, y: area.minY), CGPoint(x: area.maxX, y: area.minY),
                       CGPoint(x: area.minX, y: area.maxY), CGPoint(x: area.maxX, y: area.maxY)]
        return corners.map { hypot($0.x - openCenter.x, $0.y - openCenter.y) }.max() ?? 400
    }

    private func circle(_ radius: CGFloat) -> CGPath {
        CGPath(ellipseIn: CGRect(x: openCenter.x - radius, y: openCenter.y - radius, width: radius * 2, height: radius * 2),
               transform: nil)
    }

    private func animateMask(from: CGFloat, to: CGFloat, completion: (@MainActor () -> Void)?) {
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        CATransaction.begin()
        CATransaction.setCompletionBlock { MainActor.assumeIsolated { completion?() } }
        let animation = CABasicAnimation(keyPath: "path")
        animation.fromValue = panelMask.presentation()?.path ?? circle(from)
        animation.toValue = circle(to)
        animation.duration = reduceMotion ? 0.01 : 0.45
        animation.timingFunction = CAMediaTimingFunction(controlPoints: 0.4, 0, 0.2, 1)
        panelMask.path = circle(to)
        panelMask.add(animation, forKey: "grow")
        CATransaction.commit()
    }

    private func buildPanel(_ kind: IslandTabKind) {
        panel.subviews.forEach { $0.removeFromSuperview() }
        let back = NSButton(image: NSImage(systemSymbolName: "chevron.left", accessibilityDescription: L10n.Island.back)!,
                            target: self, action: #selector(backPressed))
        back.isBordered = false
        back.frame = NSRect(x: 0, y: panel.bounds.height - 26, width: 26, height: 26)
        back.autoresizingMask = [.minYMargin]
        back.toolTip = L10n.Island.back
        // Readable over a picture, such as Mirror's.
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.85)
        shadow.shadowBlurRadius = 4
        shadow.shadowOffset = NSSize(width: 0, height: -1)
        back.shadow = shadow
        back.contentTintColor = IslandUI.primary

        if kind.isAction {
            let controls = ActionControls(kind: kind, actions: actions) { [weak self] in self?.closePanel(animated: true) }
            controls.stack.translatesAutoresizingMaskIntoConstraints = false
            panel.addSubview(controls.stack)
            NSLayoutConstraint.activate([
                controls.stack.centerXAnchor.constraint(equalTo: panel.centerXAnchor),
                controls.stack.centerYAnchor.constraint(equalTo: panel.centerYAnchor)
            ])
            controls.rebuild()
            self.controls = controls
        } else {
            // A whole tab: its view fills the panel beside the Back button.
            let content = contentFor(kind)
            content.view.removeFromSuperview()
            content.view.frame = NSRect(x: 30, y: 0, width: panel.bounds.width - 30, height: panel.bounds.height)
            content.view.autoresizingMask = [.width, .height]
            content.view.translatesAutoresizingMaskIntoConstraints = true
            panel.addSubview(content.view)
            content.willShow()
            embedded = content
            view.window?.makeFirstResponder(content.firstResponder ?? view.window?.contentView)
        }
        panel.addSubview(back)
    }

    @objc private func backPressed() {
        lastOpened = nil
        closePanel(animated: true)
    }
}

/// A quick action as a tab of its own: its controls, always open.
@MainActor
final class ActionContent: IslandContent {
    private let host = NSView()
    var view: NSView { host }
    private let controls: ActionControls

    init(kind: IslandTabKind, actions: IslandActions) {
        controls = ActionControls(kind: kind, actions: actions, onDone: nil)
        controls.stack.translatesAutoresizingMaskIntoConstraints = false
        host.addSubview(controls.stack)
        NSLayoutConstraint.activate([
            controls.stack.centerXAnchor.constraint(equalTo: host.centerXAnchor),
            controls.stack.centerYAnchor.constraint(equalTo: host.centerYAnchor)
        ])
    }

    func willShow() { controls.rebuild() }

    func refresh() { controls.refresh() }
}

/// The controls of a quick action: keep awake's durations, the timer, the stopwatch, or
/// a way to the Clock app. Plain text choices (the selected one bright) and blue actions.
@MainActor
final class ActionControls {
    let stack = NSStackView()
    private let kind: IslandTabKind
    private let actions: IslandActions
    /// Called after an action that is done with the controls (turning on, starting); nil
    /// keeps them showing, with the new state.
    private let onDone: (() -> Void)?
    /// The last time picked, kept across openings and launches: minutes, nil for "until
    /// turned off".
    private var awakeChoice: Int? {
        get {
            let defaults = UserDefaults.standard
            guard defaults.object(forKey: Self.awakeKey) != nil else { return 60 }
            let value = defaults.integer(forKey: Self.awakeKey)
            return value > 0 ? value : nil
        }
        set { UserDefaults.standard.set(newValue ?? 0, forKey: Self.awakeKey) }
    }
    /// The last timer length picked, in seconds, kept the same way.
    private var timerChoice: Int {
        get { (UserDefaults.standard.object(forKey: Self.timerKey) as? Int) ?? 600 }
        set { UserDefaults.standard.set(newValue, forKey: Self.timerKey) }
    }
    private static let awakeKey = "island.keepAwake.last"
    private static let timerKey = "island.timer.last"
    /// The last time the keyboard was locked for, in seconds, kept the same way.
    private var keyboardChoice: Int {
        get { (UserDefaults.standard.object(forKey: Self.keyboardKey) as? Int) ?? 60 }
        set { UserDefaults.standard.set(newValue, forKey: Self.keyboardKey) }
    }
    private static let keyboardKey = "island.keyboardLock.last"
    /// The quality and what to record, as last picked, kept the same way.
    private var recordChoice: RecordQuality {
        get { UserDefaults.standard.string(forKey: Self.recordKey).flatMap(RecordQuality.init(rawValue:)) ?? .small }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: Self.recordKey) }
    }
    private static let recordKey = "island.recorder.last"
    private var recordSource: RecordSource {
        get { UserDefaults.standard.string(forKey: Self.sourceKey).flatMap(RecordSource.init(rawValue:)) ?? .screen }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: Self.sourceKey) }
    }
    private static let sourceKey = "island.recorder.source"
    /// Both off until picked. The microphone only counts while macOS allows it.
    private var recordSound: RecordSound {
        get {
            RecordSound(mac: UserDefaults.standard.bool(forKey: Self.macSoundKey),
                        microphone: UserDefaults.standard.bool(forKey: Self.microphoneKey) && Microphone.isAllowed)
        }
        set {
            UserDefaults.standard.set(newValue.mac, forKey: Self.macSoundKey)
            UserDefaults.standard.set(newValue.microphone, forKey: Self.microphoneKey)
        }
    }
    private static let macSoundKey = "island.recorder.macSound"
    private static let microphoneKey = "island.recorder.microphone"
    /// The height the recorder's choices need, more than one row of buttons has.
    static let recorderHeight: CGFloat = 172
    /// What the keyboard's controls were built for: it unlocks by itself.
    private var keyboardShown = (locked: false, failed: false)
    /// What the recorder's controls were built for: macOS can end a recording too.
    private var recordingShown = false
    private weak var macSoundTile: ChoiceTile?
    private weak var microphoneTile: ChoiceTile?
    private var bigTime: NSTextField?
    private var lidSwitch: NSSwitch?
    /// Under the switch while it is on and the charger is not connected.
    private var lidWarning: NSStackView?
    /// Keep awake's controls in a panel at its lowest settings.
    private var isTight = false
    /// Redraws the stopwatch's milliseconds while it runs and shows.
    private var fastTimer: Timer?

    /// The times offered, as set in guBOX: keep awake in minutes, the timer in seconds.
    static var keepAwakeChoices = IslandSettings.defaultKeepAwakeMinutes
    static var timerChoices = IslandSettings.defaultTimerSeconds

    init(kind: IslandTabKind, actions: IslandActions, onDone: (() -> Void)?) {
        self.kind = kind
        self.actions = actions
        self.onDone = onDone
        stack.orientation = .vertical
        stack.spacing = 14
        rebuild()
    }

    /// Closes the panel and starts the presentation tools.
    static var onPresent: (() -> Void)?
    /// Closes the panel, and starts recording or choosing what to record.
    static var onRecord: ((RecordSource, RecordQuality, RecordSound) -> Void)?

    static func openClock() {
        if let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.clock") {
            NSWorkspace.shared.open(app)
        }
    }

    /// The short status under a round button: time left, or nothing.
    static func status(for kind: IslandTabKind, actions: IslandActions) -> String {
        switch kind {
        case .keepAwake:
            guard actions.keepsAwake else { return "" }
            return actions.keepAwakeUntil.map { formatDuration($0.timeIntervalSinceNow) } ?? L10n.Island.on
        case .timer:
            if actions.timerFinishedAt != nil { return "0:00" }
            return actions.timerIsSet ? formatDuration(actions.timerLeft) : ""
        case .stopwatch:
            return actions.stopwatchIsSet ? formatDuration(actions.stopwatchElapsed) : ""
        case .keyboardLock:
            return actions.keyboardLockedUntil.map { formatDuration($0.timeIntervalSinceNow) } ?? ""
        case .recorder:
            return actions.recorder.isOn ? formatDuration(actions.recorder.elapsed) : ""
        default:
            return ""
        }
    }

    private func done() {
        if let onDone { onDone() } else { rebuild() }
    }

    /// Rebuilds the controls for the current state.
    func rebuild() {
        stack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        bigTime = nil
        lidSwitch = nil
        lidWarning = nil
        switch kind {
        case .keepAwake:
            // The lid's switch needs more room than the panel has at its lowest settings.
            let room = stack.superview?.bounds.height ?? 0
            isTight = LidAwake.isAvailable && room > 0 && room < 150
            stack.spacing = isTight ? 5 : 14
            if !isTight {
                stack.addArrangedSubview(IslandUI.label(L10n.Island.buttonKeepAwake, size: 15, weight: .medium))
            }
            if actions.keepsAwake {
                bigTime = time(Self.status(for: .keepAwake, actions: actions))
                stack.addArrangedSubview(bigTime!)
                addLidChoice()
                stack.addArrangedSubview(action(L10n.Island.turnOff) { [weak self] in
                    self?.actions.stopKeepingAwake()
                    self?.rebuild()
                })
            } else {
                if let chosen = awakeChoice, !Self.keepAwakeChoices.contains(chosen) {
                    awakeChoice = Self.keepAwakeChoices.contains(60) ? 60 : Self.keepAwakeChoices.first
                }
                let choices: [(String, Int?)] = Self.keepAwakeChoices.map { (formatMinutes($0), $0) } + [(L10n.Island.untilOff, nil)]
                stack.addArrangedSubview(options(choices.map(\.0), selected: choices.firstIndex { $0.1 == awakeChoice } ?? 0) { [weak self] index in
                    self?.awakeChoice = choices[index].1
                })
                addLidChoice()
                stack.addArrangedSubview(action(L10n.Island.turnOn) { [weak self] in
                    guard let self else { return }
                    self.actions.keepAwake(minutes: self.awakeChoice)
                    self.done()
                })
            }
        case .timer:
            if actions.timerIsSet || actions.timerFinishedAt != nil {
                bigTime = time(actions.timerFinishedAt != nil ? "0:00" : formatDuration(actions.timerLeft))
                stack.addArrangedSubview(bigTime!)
                var row: [NSView] = []
                if actions.timerEnd != nil {
                    row.append(action(L10n.Island.timerPause) { [weak self] in self?.actions.pauseTimer(); self?.rebuild() })
                } else if actions.timerPausedLeft != nil {
                    row.append(action(L10n.Island.timerResume) { [weak self] in self?.actions.resumeTimer(); self?.rebuild() })
                }
                row.append(action(L10n.Island.timerCancel, color: IslandUI.secondary) { [weak self] in
                    self?.actions.cancelTimer()
                    self?.rebuild()
                })
                stack.addArrangedSubview(hstack(row))
            } else {
                let choices = Self.timerChoices
                if !choices.contains(timerChoice) { timerChoice = choices.contains(600) ? 600 : choices.first ?? 600 }
                bigTime = time(formatDuration(TimeInterval(timerChoice)))
                stack.addArrangedSubview(bigTime!)
                stack.addArrangedSubview(options(choices.map { TimeChoice.label(seconds: $0) },
                                                 selected: choices.firstIndex(of: timerChoice) ?? 0) { [weak self] index in
                    guard let self else { return }
                    self.timerChoice = choices[index]
                    self.bigTime?.stringValue = formatDuration(TimeInterval(self.timerChoice))
                })
                stack.addArrangedSubview(action(L10n.Island.start) { [weak self] in
                    guard let self else { return }
                    self.actions.startTimer(seconds: self.timerChoice)
                    self.done()
                })
            }
        case .stopwatch:
            bigTime = time(formatPrecise(actions.stopwatchElapsed))
            stack.addArrangedSubview(bigTime!)
            let toggle = actions.stopwatchRuns
                ? action(L10n.Island.timerPause) { [weak self] in self?.actions.pauseStopwatch(); self?.rebuild() }
                : action(actions.stopwatchIsSet ? L10n.Island.timerResume : L10n.Island.start) { [weak self] in
                    self?.actions.startStopwatch()
                    self?.rebuild()
                }
            stack.addArrangedSubview(hstack([toggle, action(L10n.Island.stopwatchReset, color: IslandUI.secondary) { [weak self] in
                self?.actions.resetStopwatch()
                self?.rebuild()
            }]))
        case .clock:
            bigTime = time(Date().formatted(date: .omitted, time: .shortened))
            stack.addArrangedSubview(bigTime!)
            stack.addArrangedSubview(action(L10n.Island.openClock) { Self.openClock() })
        case .present:
            stack.addArrangedSubview(IslandUI.label(L10n.Present.title, size: 15, weight: .medium))
            stack.addArrangedSubview(action(L10n.Present.start) { Self.onPresent?() })
        case .keyboardLock:
            buildKeyboard()
        case .recorder:
            buildRecorder()
        default:
            break
        }
        runFastTimer()
    }

    /// Milliseconds change faster than the once-a-second tick: a quick timer, only while
    /// the stopwatch runs and its controls are on screen.
    private func runFastTimer() {
        guard kind == .stopwatch, actions.stopwatchRuns, fastTimer == nil, stack.window?.isVisible == true else { return }
        let timer = Timer(timeInterval: 1.0 / 30, repeats: true) { timer in
            nonisolated(unsafe) let timer = timer
            MainActor.assumeIsolated { [weak self] in
                guard let self else { timer.invalidate(); return }
                self.fastTick()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        fastTimer = timer
    }

    private func fastTick() {
        guard actions.stopwatchRuns, stack.window?.isVisible == true, let bigTime else {
            fastTimer?.invalidate()
            fastTimer = nil
            return
        }
        bigTime.stringValue = formatPrecise(actions.stopwatchElapsed)
    }

    /// Keeps the big time current.
    func refresh() {
        showLidState()
        if kind == .keyboardLock, keyboardShown != (actions.keyboardLockedUntil != nil, actions.keyboardLockFailed) { rebuild() }
        if kind == .recorder, recordingShown != actions.recorder.isOn { rebuild() }
        guard let bigTime else { return }
        switch kind {
        case .keepAwake where actions.keepsAwake: bigTime.stringValue = Self.status(for: .keepAwake, actions: actions)
        case .timer where actions.timerIsSet: bigTime.stringValue = formatDuration(actions.timerLeft)
        case .stopwatch: bigTime.stringValue = formatPrecise(actions.stopwatchElapsed)
        case .keyboardLock, .recorder: bigTime.stringValue = Self.status(for: kind, actions: actions)
        case .clock: bigTime.stringValue = Date().formatted(date: .omitted, time: .shortened)
        default: break
        }
        runFastTimer()
    }

    // MARK: Lid

    /// A switch to stay awake with the lid closed too, with a warning behind its question mark,
    /// and one under it without the charger.
    private func addLidChoice() {
        guard LidAwake.isAvailable else { return }
        let toggle = ClosureSwitch { [weak self] isOn in
            guard let lid = self?.actions.lid else { return }
            if isOn { lid.turnOn() } else { lid.turnOff() }
        }
        toggle.controlSize = .mini
        toggle.setAccessibilityLabel(L10n.Island.awakeLid)
        lidSwitch = toggle
        actions.lid.watchPower()
        let row = hstack([IslandUI.label(L10n.Island.awakeLid, size: 13), HelpMark(L10n.Island.awakeLidWarning), toggle])
        row.spacing = 8
        stack.addArrangedSubview(row)
        let warning = IslandUI.warning(L10n.Island.awakeLidNoPower)
        stack.addArrangedSubview(warning)
        lidWarning = warning
        showLidState()
    }

    private func showLidState() {
        lidSwitch?.state = actions.lid.state == .off ? .off : .on
        lidSwitch?.isEnabled = actions.lid.state != .asking
        let warns = actions.lid.state != .off && !actions.lid.isOnPower
        lidWarning?.isHidden = !warns
        // A low panel has no room for the warning with everything else at full size.
        let isLow = (stack.superview?.bounds.height ?? 0) < 200
        if isTight {
            bigTime?.font = Self.timeFont(warns ? 26 : 40)
        } else {
            stack.spacing = warns && isLow ? 5 : 14
        }
        let padding: CGFloat = isTight ? 3 : isLow ? 6 : 9
        lidWarning?.edgeInsets.top = padding
        lidWarning?.edgeInsets.bottom = padding
        lidWarning?.layer?.cornerRadius = isTight ? 6 : 10
    }

    // MARK: Keyboard

    /// Stays on the countdown after locking: the way to unlock is right there.
    private func buildKeyboard() {
        stack.spacing = 14
        let isLocked = actions.keyboardLockedUntil != nil
        keyboardShown = (isLocked, actions.keyboardLockFailed)
        if isLocked {
            bigTime = time(Self.status(for: .keyboardLock, actions: actions))
            stack.addArrangedSubview(bigTime!)
            stack.addArrangedSubview(action(L10n.Island.keyboardUnlock) { [weak self] in self?.actions.unlockKeyboard() })
            return
        }
        stack.addArrangedSubview(IslandUI.label(L10n.Island.buttonKeyboardLock, size: 15, weight: .medium))
        // macOS 14 lets only root turn letters off.
        guard BuiltInKeyboard.exists, #available(macOS 15, *) else {
            stack.addArrangedSubview(IslandUI.label(BuiltInKeyboard.exists ? L10n.Island.keyboardSystem : L10n.Island.keyboardNone,
                                                    color: IslandUI.secondary))
            return
        }
        let choices = IslandSettings.keyboardLockSeconds
        if !choices.contains(keyboardChoice) { keyboardChoice = 60 }
        stack.addArrangedSubview(options(choices.map { TimeChoice.label(seconds: $0) },
                                         selected: choices.firstIndex(of: keyboardChoice) ?? 0) { [weak self] index in
            self?.keyboardChoice = choices[index]
        })
        let note = IslandUI.label(actions.keyboardLockFailed ? L10n.Island.keyboardFailed : L10n.Island.keyboardHowTo,
                                  size: 11, color: IslandUI.secondary, lines: 2)
        note.alignment = .center
        note.preferredMaxLayoutWidth = 360
        stack.addArrangedSubview(note)
        let lock = action(L10n.Island.keyboardLock) { [weak self] in
            guard let self else { return }
            self.actions.lockKeyboard(seconds: self.keyboardChoice)
        }
        stack.addArrangedSubview(actions.keyboardLockFailed
            ? hstack([lock, action(L10n.Island.openSettings, color: IslandUI.secondary) { IslandUI.openPrivacySettings("Privacy_ListenEvent") }])
            : lock)
    }

    // MARK: Screen recorder

    private func buildRecorder() {
        recordingShown = actions.recorder.isOn
        if recordingShown {
            bigTime = time(Self.status(for: .recorder, actions: actions))
            stack.addArrangedSubview(bigTime!)
            stack.addArrangedSubview(action(L10n.Recorder.stop, color: .systemRed) { [weak self] in self?.actions.recorder.stop() })
            return
        }
        if ScreenAccess.isAllowed {
            buildRecordChoices()
            return
        }
        stack.addArrangedSubview(IslandUI.label(L10n.Recorder.title, size: 15, weight: .medium))
        let wasAsked = ScreenAccess.wasAsked
        stack.addArrangedSubview(note(wasAsked ? L10n.Recorder.reopenDetail : L10n.Recorder.permission))
        if wasAsked {
            stack.addArrangedSubview(hstack([action(L10n.Recorder.reopen) { GuBoxProcess.reopen() },
                                             action(L10n.Island.openSettings, color: IslandUI.secondary) { ScreenAccess.ask() }]))
        } else {
            stack.addArrangedSubview(action(L10n.Recorder.allow) { [weak self] in
                ScreenAccess.ask()
                self?.rebuild()
            })
        }
    }

    /// What to record and how well, side by side, over the sound and the button that starts.
    private func buildRecordChoices() {
        let sources = RecordSource.allCases, qualities = RecordQuality.allCases
        let room = stack.superview?.bounds.size ?? .zero
        // Clear of the Back button, and no wider than looks good.
        let width = room.width > 0 ? min(104, floor((room.width - 52 - 46) / 5)) : 104
        let line = NSView()
        line.wantsLayer = true
        line.layer?.backgroundColor = NSColor(white: 1, alpha: 0.14).cgColor
        line.translatesAutoresizingMaskIntoConstraints = false
        let choices = NSStackView(views: [
            tiles(L10n.Recorder.source, sources.map { ($0.title, $0.symbol) }, width: width,
                  selected: sources.firstIndex(of: recordSource) ?? 0) { [weak self] in self?.recordSource = sources[$0] },
            line,
            tiles(L10n.Recorder.quality, qualities.map { ($0.title, $0.symbol) }, width: width,
                  selected: qualities.firstIndex(of: recordChoice) ?? 0) { [weak self] in self?.recordChoice = qualities[$0] }
        ])
        choices.spacing = 12
        NSLayoutConstraint.activate([line.widthAnchor.constraint(equalToConstant: 1),
                                     line.heightAnchor.constraint(equalTo: choices.heightAnchor)])
        let macSound = ChoiceTile(title: L10n.Recorder.macSound, symbol: "speaker.wave.2") { [weak self] in
            self?.recordSound.mac.toggle()
            self?.showSound()
        }
        let microphone = ChoiceTile(title: L10n.Recorder.microphone, symbol: "mic") { [weak self] in self?.pickMicrophone() }
        (macSoundTile, microphoneTile) = (macSound, microphone)
        let sounds = hstack([macSound, microphone])
        sounds.spacing = 7
        let bottom = NSStackView(views: [sounds, RecordButton { [weak self] in
            guard let self else { return }
            Self.onRecord?(self.recordSource, self.recordChoice, self.recordSound)
        }])
        bottom.distribution = .equalSpacing
        stack.spacing = 12
        stack.addArrangedSubview(choices)
        stack.addArrangedSubview(bottom)
        bottom.widthAnchor.constraint(equalTo: choices.widthAnchor).isActive = true
        // Left out where the panel is at its lowest.
        if room.height == 0 || room.height >= Self.recorderHeight { stack.addArrangedSubview(note(L10n.Recorder.howTo)) }
        showSound()
    }

    private func showSound() {
        macSoundTile?.isChosen = recordSound.mac
        microphoneTile?.isChosen = recordSound.microphone
    }

    /// The first time, macOS asks whether guBOX may listen; once refused, only its settings
    /// can allow it.
    private func pickMicrophone() {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized:
            recordSound.microphone.toggle()
            showSound()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .audio) { isAllowed in
                DispatchQueue.main.async { [weak self] in
                    self?.recordSound.microphone = isAllowed
                    self?.showSound()
                }
            }
        default:
            IslandUI.openPrivacySettings("Privacy_Microphone")
        }
    }

    /// Choices as buttons, under the name of what they choose.
    private func tiles(_ name: String, _ choices: [(title: String, symbol: String)], width: CGFloat, selected: Int,
                       onPick: @escaping (Int) -> Void) -> NSStackView {
        let row = hstack([])
        row.spacing = 7
        for (index, choice) in choices.enumerated() {
            let tile = ChoiceTile(title: choice.title, symbol: choice.symbol, width: width) { [weak row] in
                onPick(index)
                for (other, tile) in (row?.arrangedSubviews ?? []).enumerated() { (tile as? ChoiceTile)?.isChosen = other == index }
            }
            tile.isChosen = index == selected
            row.addArrangedSubview(tile)
        }
        let group = NSStackView(views: [IslandUI.label(name, size: 12, color: IslandUI.secondary), row])
        group.orientation = .vertical
        group.alignment = .leading
        group.spacing = 7
        return group
    }

    // MARK: Plain controls

    private func note(_ text: String) -> NSTextField {
        let note = IslandUI.label(text, size: 11, color: IslandUI.secondary, lines: 2)
        note.alignment = .center
        note.preferredMaxLayoutWidth = 360
        return note
    }

    private func time(_ text: String) -> NSTextField {
        let label = IslandUI.label(text)
        label.font = Self.timeFont(40)
        return label
    }

    private static func timeFont(_ size: CGFloat) -> NSFont { .monospacedDigitSystemFont(ofSize: size, weight: .regular) }

    private func hstack(_ views: [NSView]) -> NSStackView {
        let row = NSStackView(views: views)
        row.orientation = .horizontal
        row.spacing = 16
        return row
    }

    /// Text choices: the selected one bright, the others dim.
    private func options(_ titles: [String], selected: Int, onPick: @escaping (Int) -> Void) -> NSStackView {
        var buttons: [NSButton] = []
        func paint(_ chosen: Int) {
            for (index, button) in buttons.enumerated() {
                button.attributedTitle = NSAttributedString(string: titles[index], attributes: [
                    .foregroundColor: index == chosen ? IslandUI.primary : IslandUI.secondary,
                    .font: NSFont.systemFont(ofSize: 14, weight: index == chosen ? .medium : .regular)
                ])
            }
        }
        for index in titles.indices {
            let button = ClosureButton { onPick(index); paint(index) }
            button.isBordered = false
            buttons.append(button)
        }
        paint(selected)
        let row = hstack(buttons)
        row.spacing = 10
        return row
    }

    private func action(_ title: String, color: NSColor = .systemBlue, handler: @escaping () -> Void) -> NSButton {
        let button = ClosureButton(handler: handler)
        button.isBordered = false
        button.attributedTitle = NSAttributedString(string: title, attributes: [
            .foregroundColor: color, .font: NSFont.systemFont(ofSize: 15, weight: .medium)
        ])
        return button
    }
}

/// Lays the buttons out in rows of the set number of columns: the columns share the width evenly, and the rows
/// fill from the top left, so a short last row sits on the left.
final class FeaturesView: NSView {
    var buttons: [FeatureButton] = []
    static let rowGap: CGFloat = 8
    static let topInset: CGFloat = 6

    /// Columns as set.
    var columns = 8

    /// The height `count` buttons need in `columns` columns, one row at least.
    static func height(for count: Int, columns: Int) -> CGFloat {
        let columns = max(1, columns)
        let rows = CGFloat(max(1, (count + columns - 1) / columns))
        return topInset + rows * FeatureButton.size.height + (rows - 1) * rowGap
    }

    override func layout() {
        super.layout()
        let size = FeatureButton.size
        let columns = max(1, columns)
        let column = bounds.width / CGFloat(columns)
        for (index, button) in buttons.enumerated() {
            let row = CGFloat(index / columns)
            let col = CGFloat(index % columns)
            button.frame = NSRect(x: col * column + (column - size.width) / 2,
                                  y: bounds.height - Self.topInset - (row + 1) * size.height - row * Self.rowGap,
                                  width: size.width, height: size.height)
        }
    }
}

/// A round button with its name under it, and a short status (time left) under that.
@MainActor
final class FeatureButton: NSView {
    let kind: IslandTabKind
    var onPress: ((FeatureButton) -> Void)?
    private let circle = NSView()
    private let statusLabel = IslandUI.label("", size: 11)
    static let diameter: CGFloat = 58
    static let size = NSSize(width: 96, height: 112)

    var status: String {
        get { statusLabel.stringValue }
        set { statusLabel.stringValue = newValue }
    }

    /// The circle's centre in this view's coordinates.
    var circleCenter: CGPoint { CGPoint(x: circle.frame.midX, y: circle.frame.midY) }

    init(kind: IslandTabKind) {
        self.kind = kind
        super.init(frame: NSRect(origin: .zero, size: Self.size))
        toolTip = kind.caption
        circle.wantsLayer = true
        circle.layer?.cornerRadius = Self.diameter / 2
        circle.layer?.backgroundColor = NSColor(white: 1, alpha: 0.09).cgColor
        circle.frame = NSRect(x: (Self.size.width - Self.diameter) / 2, y: Self.size.height - Self.diameter,
                              width: Self.diameter, height: Self.diameter)
        addSubview(circle)

        let icon = NSImageView(frame: circle.bounds)
        icon.image = NSImage(systemSymbolName: kind.symbol, accessibilityDescription: kind.title)?
            .withSymbolConfiguration(.init(pointSize: 22, weight: .regular))
        icon.contentTintColor = IslandUI.primary
        icon.imageScaling = .scaleNone
        circle.addSubview(icon)

        let name = IslandUI.label(kind.title, size: 12, color: IslandUI.secondary)
        name.translatesAutoresizingMaskIntoConstraints = true
        name.alignment = .center
        name.frame = NSRect(x: 0, y: 30, width: Self.size.width, height: 16)
        addSubview(name)

        statusLabel.translatesAutoresizingMaskIntoConstraints = true
        statusLabel.font = .monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        statusLabel.textColor = .systemOrange
        statusLabel.alignment = .center
        statusLabel.frame = NSRect(x: 0, y: 10, width: Self.size.width, height: 15)
        addSubview(statusLabel)
    }

    required init?(coder: NSCoder) { nil }

    override func mouseDown(with event: NSEvent) { circle.layer?.opacity = 0.7 }

    override func mouseUp(with event: NSEvent) {
        circle.layer?.opacity = 1
        if bounds.contains(convert(event.locationInWindow, from: nil)) { onPress?(self) }
    }
}

/// A switch that runs a closure with its new state.
final class ClosureSwitch: NSSwitch {
    private let handler: (Bool) -> Void

    init(handler: @escaping (Bool) -> Void) {
        self.handler = handler
        super.init(frame: .zero)
        appearance = NSAppearance(named: .darkAqua)
        target = self
        action = #selector(run)
    }

    required init?(coder: NSCoder) { nil }

    @objc private func run() { handler(state == .on) }
}

/// A button with an icon over its text, or before it when no width is given: a chosen one is
/// bright, in a coloured edge.
final class ChoiceTile: ClosureButton {
    private let icon: NSImageView
    private let label: NSTextField

    var isChosen = false { didSet { paint() } }

    init(title: String, symbol: String, width: CGFloat? = nil, handler: @escaping () -> Void) {
        icon = IslandUI.symbol(symbol, size: width == nil ? 14 : 18, weight: .regular)
        label = IslandUI.label(title, size: width ?? 90 < 90 ? 11 : 12)
        super.init(handler: handler)
        self.title = ""
        isBordered = false
        wantsLayer = true
        layer?.cornerRadius = 10
        layer?.borderColor = IslandUI.chosen.cgColor
        setAccessibilityRole(width == nil ? .checkBox : .radioButton)
        setAccessibilityLabel(title)
        translatesAutoresizingMaskIntoConstraints = false
        addSubview(icon)
        addSubview(label)
        NSLayoutConstraint.activate(width.map { [
            widthAnchor.constraint(equalToConstant: $0),
            heightAnchor.constraint(equalToConstant: 58),
            icon.centerXAnchor.constraint(equalTo: centerXAnchor),
            icon.centerYAnchor.constraint(equalTo: topAnchor, constant: 21),
            label.centerXAnchor.constraint(equalTo: centerXAnchor),
            label.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -8)
        ] } ?? [
            heightAnchor.constraint(equalToConstant: 32),
            // The same place for the text, whatever the icon's width.
            icon.centerXAnchor.constraint(equalTo: leadingAnchor, constant: 21),
            icon.centerYAnchor.constraint(equalTo: centerYAnchor),
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 36),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
            trailingAnchor.constraint(equalTo: label.trailingAnchor, constant: 13)
        ])
        paint()
    }

    required init?(coder: NSCoder) { nil }

    private func paint() {
        let color = isChosen ? IslandUI.primary : IslandUI.secondary
        icon.contentTintColor = color
        label.textColor = color
        layer?.backgroundColor = (isChosen ? IslandUI.chosen.withAlphaComponent(0.27) : IslandUI.tile).cgColor
        layer?.borderWidth = isChosen ? 1 : 0
        setAccessibilityValue(isChosen)
    }

    /// Clicks on the icon and the text are the button's.
    override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }
}

/// A button that runs a closure.
class ClosureButton: NSButton {
    private let handler: () -> Void

    init(handler: @escaping () -> Void) {
        self.handler = handler
        super.init(frame: .zero)
        target = self
        action = #selector(run)
    }

    required init?(coder: NSCoder) { nil }

    @objc private func run() { handler() }
}

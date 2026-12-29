import AppKit
import GuBoxCore
import IOKit.pwr_mgt
import GuBoxKit

/// The state behind the round buttons: keep awake, the timer and the stopwatch. They keep
/// running while the island is closed; the timer and the stopwatch then show beside the notch.
@MainActor
final class IslandActions {
    /// Something changed that the buttons or the live pill show.
    var onChange: (() -> Void)?
    /// The timer ran out.
    var onTimerFinished: (() -> Void)?
    /// Keep awake's chosen time ran out; not called when it is turned off by hand.
    var onKeepAwakeFinished: (() -> Void)?

    // MARK: Keep awake

    /// Keeps the Mac awake with its lid closed too, while keep awake is on.
    let lid = LidAwake()
    private var assertion: IOPMAssertionID = 0
    private(set) var keepAwakeUntil: Date?
    private(set) var keepsAwake = false
    /// How long keep awake was last turned on for, in seconds, for its alert.
    private(set) var keepAwakeLength = 0
    /// Little time is left: the icon blinks beside the notch.
    private(set) var keepAwakeEnding = false
    /// Seconds left below which `keepAwakeEnding` is set; 0 is never.
    var keepAwakeWarning = 0 {
        didSet {
            guard keepAwakeWarning != oldValue else { return }
            updateKeepAwakeEnding()
            onChange?()
        }
    }

    private func updateKeepAwakeEnding() {
        let left = keepAwakeUntil?.timeIntervalSinceNow ?? 0
        keepAwakeEnding = left > 0 && left < TimeInterval(keepAwakeWarning)
    }

    /// The agents that asked for it, and until when. Empty when the user turned it on.
    private var agentsAwake: [String: Date] = [:]

    /// For an agent, never with the lid closed. What the user turned on stays as it is.
    func keepAwake(minutes: Int?, agent: String) -> AgentReply {
        if keepsAwake, agentsAwake.isEmpty {
            guard minutes != nil else { return .done("The user keeps the Mac awake; that stays on.") }
            let end = keepAwakeUntil.map { "for \(max(1, Int(($0.timeIntervalSinceNow / 60).rounded()))) more minutes" } ?? "until the user turns it off"
            return .done("The user already keeps the Mac awake, \(end). That was left as it is.")
        }
        var agents = agentsAwake.filter { $0.value > Date() }
        agents[agent] = minutes.map { Date().addingTimeInterval(TimeInterval($0 * 60)) }
        guard let end = agents.values.max() else {
            stopKeepingAwake()
            return .done("The Mac may sleep again.")
        }
        // Rounded up, as the time that is left is never a whole minute.
        keepAwake(minutes: Int((end.timeIntervalSinceNow / 60).rounded(.up)), lid: false)
        guard keepsAwake else { return .failed("macOS refused to stay awake.") }
        agentsAwake = agents
        return .done(minutes == nil ? "Another session still keeps the Mac awake." : "The Mac stays awake with its lid open. The user can turn it off in the Notch.")
    }

    /// `minutes` nil: until turned off.
    func keepAwake(minutes: Int?, lid keepsWithLidClosed: Bool = true) {
        stopKeepingAwake()
        let reason = "guBOX Notch: Keep awake" as CFString
        guard IOPMAssertionCreateWithName(kIOPMAssertPreventUserIdleDisplaySleep as CFString,
                                          IOPMAssertionLevel(kIOPMAssertionLevelOn), reason, &assertion) == kIOReturnSuccess
        else { return }
        keepsAwake = true
        lid.isNeeded = keepsWithLidClosed
        keepAwakeUntil = minutes.map { Date().addingTimeInterval(TimeInterval($0 * 60)) }
        keepAwakeLength = (minutes ?? 0) * 60
        updateKeepAwakeEnding()
        updateTicker()
        onChange?()
    }

    func stopKeepingAwake() {
        if keepsAwake { IOPMAssertionRelease(assertion) }
        keepsAwake = false
        agentsAwake = [:]
        lid.isNeeded = false
        keepAwakeUntil = nil
        keepAwakeEnding = false
        updateTicker()
        onChange?()
    }

    // MARK: Keyboard

    private(set) var keyboardLockedUntil: Date?
    /// macOS refused the last lock.
    private(set) var keyboardLockFailed = false
    private var keyboardLock: KeyboardLock?
    private var keyboardObservers: [(NotificationCenter, NSObjectProtocol)] = []

    func lockKeyboard(seconds: Int) {
        guard keyboardLock == nil else { return }
        keyboardLockFailed = false
        let until = Date().addingTimeInterval(TimeInterval(seconds))
        keyboardLock = KeyboardLock(seconds: seconds) { [weak self] in
            DispatchQueue.main.async { self?.keyboardUnlocked(until) }
        }
        guard keyboardLock != nil else { keyboardLockFailed = true; onChange?(); return }
        keyboardLockedUntil = until
        // The password has to be typed at a locked screen, after sleep, or by another user.
        let workspace = NSWorkspace.shared.notificationCenter
        for (center, name) in [(workspace, NSWorkspace.willSleepNotification), (workspace, NSWorkspace.sessionDidResignActiveNotification),
                               (DistributedNotificationCenter.default(), Notification.Name("com.apple.screenIsLocked"))] {
            keyboardObservers.append((center, center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.unlockKeyboard() }
            }))
        }
        updateTicker()
        onChange?()
    }

    /// The keyboard works again a moment later.
    func unlockKeyboard() { keyboardLock?.unlock() }

    /// `until` tells the lock that ended from one macOS refused.
    private func keyboardUnlocked(_ until: Date) {
        guard keyboardLockedUntil == until else { return }
        keyboardLock = nil
        keyboardLockedUntil = nil
        keyboardObservers.forEach { $0.removeObserver($1) }
        keyboardObservers = []
        updateTicker()
        onChange?()
    }

    // MARK: Screen recording

    let recorder = ScreenRecorder()

    /// The time beside the notch, and what the recorder's controls show.
    func recorderChanged() {
        updateTicker()
        onChange?()
    }

    // MARK: Timer

    private(set) var timerEnd: Date?
    /// Set while paused: what was left.
    private(set) var timerPausedLeft: TimeInterval?
    /// The timer just ran out; the pill shows it for a moment.
    private(set) var timerFinishedAt: Date?
    /// The timer's alert is up: "0:00" stays until it is dismissed.
    var holdsFinish = false

    var timerIsSet: Bool { timerEnd != nil || timerPausedLeft != nil }
    var timerLeft: TimeInterval { timerPausedLeft ?? max(0, timerEnd?.timeIntervalSinceNow ?? 0) }

    /// How long the timer last started was, in seconds, for its alert.
    private(set) var timerLength = 0

    func startTimer(seconds: Int) {
        timerLength = seconds
        timerEnd = Date().addingTimeInterval(TimeInterval(seconds))
        timerPausedLeft = nil
        timerFinishedAt = nil
        updateTicker()
        onChange?()
    }

    /// The finished timer was seen: "0:00" goes now instead of after a few seconds.
    func clearFinishedTimer() {
        holdsFinish = false
        guard timerFinishedAt != nil else { return }
        timerFinishedAt = nil
        updateTicker()
        onChange?()
    }

    func pauseTimer() {
        guard let timerEnd else { return }
        timerPausedLeft = max(0, timerEnd.timeIntervalSinceNow)
        self.timerEnd = nil
        onChange?()
    }

    func resumeTimer() {
        guard let left = timerPausedLeft else { return }
        timerEnd = Date().addingTimeInterval(left)
        timerPausedLeft = nil
        updateTicker()
        onChange?()
    }

    func cancelTimer() {
        timerEnd = nil
        timerPausedLeft = nil
        timerFinishedAt = nil
        updateTicker()
        onChange?()
    }

    // MARK: Stopwatch

    private(set) var stopwatchStart: Date?
    private(set) var stopwatchBanked: TimeInterval = 0

    var stopwatchRuns: Bool { stopwatchStart != nil }
    var stopwatchIsSet: Bool { stopwatchRuns || stopwatchBanked > 0 }
    var stopwatchElapsed: TimeInterval { stopwatchBanked + (stopwatchStart.map { -$0.timeIntervalSinceNow } ?? 0) }

    func startStopwatch() {
        guard stopwatchStart == nil else { return }
        stopwatchStart = Date()
        updateTicker()
        onChange?()
    }

    func pauseStopwatch() {
        stopwatchBanked = stopwatchElapsed
        stopwatchStart = nil
        updateTicker()
        onChange?()
    }

    func resetStopwatch() {
        stopwatchStart = nil
        stopwatchBanked = 0
        updateTicker()
        onChange?()
    }

    // MARK: Ticking

    /// Runs only while something counts, once a second.
    private var ticker: Timer?

    private var needsTicks: Bool {
        timerEnd != nil || stopwatchRuns || keepAwakeUntil != nil || timerFinishedAt != nil || keyboardLockedUntil != nil
            || recorder.isOn
    }

    private func updateTicker() {
        if needsTicks, ticker == nil {
            let timer = Timer(timeInterval: 1, repeats: true) { _ in
                MainActor.assumeIsolated { [weak self] in self?.tick() }
            }
            timer.tolerance = 0.1
            RunLoop.main.add(timer, forMode: .common)
            ticker = timer
        } else if !needsTicks {
            ticker?.invalidate()
            ticker = nil
        }
    }

    private func tick() {
        if let until = keepAwakeUntil, until <= Date() {
            stopKeepingAwake()
            onKeepAwakeFinished?()
        }
        updateKeepAwakeEnding()
        if let end = timerEnd, end <= Date() {
            timerEnd = nil
            timerFinishedAt = Date()
            NSSound(named: "Glass")?.play()
            onTimerFinished?()
        }
        if !holdsFinish, let finished = timerFinishedAt, -finished.timeIntervalSinceNow > 8 {
            timerFinishedAt = nil
        }
        updateTicker()
        onChange?()
    }

    // MARK: What the pill shows

    /// The icon and time beside the notch.
    struct Live {
        /// Nil when only keep awake's blinking icon shows.
        var symbol: String?
        var text: String
        var alert = false
        var isRecording = false
    }

    /// What shows beside the notch while the island is closed: a locked keyboard, a recording, then the timer. Keep
    /// awake's blinking icon joins it when `keepAwakeEnding`.
    var live: Live? {
        if let until = keyboardLockedUntil { return Live(symbol: "lock.fill", text: formatDuration(until.timeIntervalSinceNow)) }
        if recorder.isOn { return Live(symbol: "stop.circle.fill", text: formatDuration(recorder.elapsed), isRecording: true) }
        if timerFinishedAt != nil { return Live(symbol: "timer", text: "0:00", alert: true) }
        if timerIsSet { return Live(symbol: "timer", text: formatDuration(timerLeft)) }
        if stopwatchIsSet { return Live(symbol: "stopwatch", text: formatDuration(stopwatchElapsed)) }
        if keepAwakeEnding, let until = keepAwakeUntil {
            return Live(symbol: nil, text: formatDuration(until.timeIntervalSinceNow))
        }
        return nil
    }
}

import AppKit
import IOKit.pwr_mgt
import LookoutKit

/// The state behind the round buttons: keep awake, the timer and the stopwatch. They keep
/// running while the island is closed; the timer and the stopwatch then show beside the notch.
@MainActor
final class IslandActions {
    /// Something changed that the buttons or the live pill show.
    var onChange: (() -> Void)?

    // MARK: Keep awake

    private var assertion: IOPMAssertionID = 0
    private(set) var keepAwakeUntil: Date?
    private(set) var keepsAwake = false

    /// `minutes` nil: until turned off.
    func keepAwake(minutes: Int?) {
        stopKeepingAwake()
        let reason = "Lookout Island: Keep awake" as CFString
        guard IOPMAssertionCreateWithName(kIOPMAssertPreventUserIdleDisplaySleep as CFString,
                                          IOPMAssertionLevel(kIOPMAssertionLevelOn), reason, &assertion) == kIOReturnSuccess
        else { return }
        keepsAwake = true
        keepAwakeUntil = minutes.map { Date().addingTimeInterval(TimeInterval($0 * 60)) }
        updateTicker()
        onChange?()
    }

    func stopKeepingAwake() {
        if keepsAwake { IOPMAssertionRelease(assertion) }
        keepsAwake = false
        keepAwakeUntil = nil
        updateTicker()
        onChange?()
    }

    // MARK: Timer

    private(set) var timerEnd: Date?
    /// Set while paused: what was left.
    private(set) var timerPausedLeft: TimeInterval?
    /// The timer just ran out; the pill shows it for a moment.
    private(set) var timerFinishedAt: Date?

    var timerIsSet: Bool { timerEnd != nil || timerPausedLeft != nil }
    var timerLeft: TimeInterval { timerPausedLeft ?? max(0, timerEnd?.timeIntervalSinceNow ?? 0) }

    func startTimer(minutes: Int) {
        timerEnd = Date().addingTimeInterval(TimeInterval(minutes * 60))
        timerPausedLeft = nil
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
        timerEnd != nil || stopwatchRuns || keepAwakeUntil != nil || timerFinishedAt != nil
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
        }
        if let end = timerEnd, end <= Date() {
            timerEnd = nil
            timerFinishedAt = Date()
            NSSound(named: "Glass")?.play()
        }
        if let finished = timerFinishedAt, -finished.timeIntervalSinceNow > 8 {
            timerFinishedAt = nil
        }
        updateTicker()
        onChange?()
    }

    // MARK: What the buttons and the pill show

    func caption(for kind: IslandButtonKind) -> (text: String, isActive: Bool) {
        switch kind {
        case .keepAwake:
            guard keepsAwake else { return (kind.title, false) }
            if let until = keepAwakeUntil { return (formatDuration(until.timeIntervalSinceNow), true) }
            return (L10n.Island.on, true)
        case .timer:
            if timerFinishedAt != nil { return ("0:00", true) }
            return timerIsSet ? (formatDuration(timerLeft), timerEnd != nil) : (kind.title, false)
        case .stopwatch:
            return stopwatchIsSet ? (formatDuration(stopwatchElapsed), stopwatchRuns) : (kind.title, false)
        case .clock:
            return (kind.title, false)
        }
    }

    /// What shows beside the notch while the island is closed: the timer first.
    var live: (symbol: String, text: String, alert: Bool)? {
        if timerFinishedAt != nil { return ("timer", "0:00", true) }
        if timerIsSet { return ("timer", formatDuration(timerLeft), false) }
        if stopwatchIsSet { return ("stopwatch", formatDuration(stopwatchElapsed), false) }
        return nil
    }

    // MARK: Menus for the buttons

    func press(_ kind: IslandButtonKind, from button: RoundButton) {
        switch kind {
        case .clock:
            if let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.clock") {
                NSWorkspace.shared.open(app)
            }
        case .keepAwake:
            let menu = NSMenu()
            if keepsAwake { menu.addItem(ClosureMenuItem(L10n.Island.off) { [weak self] in self?.stopKeepingAwake() }) }
            for minutes in [15, 30, 60, 120] {
                menu.addItem(ClosureMenuItem(L10n.Island.minutes(minutes)) { [weak self] in self?.keepAwake(minutes: minutes) })
            }
            menu.addItem(ClosureMenuItem(L10n.Island.on) { [weak self] in self?.keepAwake(minutes: nil) })
            menu.popUp(positioning: nil, at: button.menuPoint, in: button)
        case .timer:
            let menu = NSMenu()
            if timerEnd != nil {
                menu.addItem(ClosureMenuItem(L10n.Island.timerPause) { [weak self] in self?.pauseTimer() })
            } else if timerPausedLeft != nil {
                menu.addItem(ClosureMenuItem(L10n.Island.timerResume) { [weak self] in self?.resumeTimer() })
            }
            if timerIsSet || timerFinishedAt != nil {
                menu.addItem(ClosureMenuItem(L10n.Island.timerCancel) { [weak self] in self?.cancelTimer() })
                menu.addItem(.separator())
            }
            for minutes in [1, 5, 10, 15, 25, 30, 45, 60] {
                menu.addItem(ClosureMenuItem(L10n.Island.minutes(minutes)) { [weak self] in self?.startTimer(minutes: minutes) })
            }
            menu.popUp(positioning: nil, at: button.menuPoint, in: button)
        case .stopwatch:
            if !stopwatchIsSet {
                startStopwatch()
                return
            }
            let menu = NSMenu()
            if stopwatchRuns {
                menu.addItem(ClosureMenuItem(L10n.Island.timerPause) { [weak self] in self?.pauseStopwatch() })
            } else {
                menu.addItem(ClosureMenuItem(L10n.Island.timerResume) { [weak self] in self?.startStopwatch() })
            }
            menu.addItem(ClosureMenuItem(L10n.Island.stopwatchReset) { [weak self] in self?.resetStopwatch() })
            menu.popUp(positioning: nil, at: button.menuPoint, in: button)
        }
    }
}

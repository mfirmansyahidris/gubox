import AppKit
import IOKit.pwr_mgt
import LookoutKit

/// The state behind the round buttons: keep awake, the timer and the stopwatch. They keep
/// running while the island is closed; the timer and the stopwatch then show beside the notch.
@MainActor
final class IslandActions {
    /// Something changed that the buttons or the live pill show.
    var onChange: (() -> Void)?
    /// The timer ran out.
    var onTimerFinished: (() -> Void)?

    // MARK: Keep awake

    private var assertion: IOPMAssertionID = 0
    private(set) var keepAwakeUntil: Date?
    private(set) var keepsAwake = false

    /// `minutes` nil: until turned off.
    func keepAwake(minutes: Int?) {
        stopKeepingAwake()
        let reason = "Lookout Notch: Keep awake" as CFString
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
            onTimerFinished?()
        }
        if !holdsFinish, let finished = timerFinishedAt, -finished.timeIntervalSinceNow > 8 {
            timerFinishedAt = nil
        }
        updateTicker()
        onChange?()
    }

    // MARK: What the pill shows

    /// What shows beside the notch while the island is closed: the timer first.
    var live: (symbol: String, text: String, alert: Bool)? {
        if timerFinishedAt != nil { return ("timer", "0:00", true) }
        if timerIsSet { return ("timer", formatDuration(timerLeft), false) }
        if stopwatchIsSet { return ("stopwatch", formatDuration(stopwatchElapsed), false) }
        return nil
    }
}

import AppKit
import Darwin
import IOKit.ps
import GuBoxCore
import GuBoxKit

/// One alert for the notch.
struct NotchAlert: Equatable {
    enum Tone {
        /// Something good: charging, charged.
        case good
        /// Worth knowing: unplugged.
        case neutral
        /// Worth acting on soon.
        case warning
        /// Act now.
        case critical
        /// Waits for an answer.
        case question

        var color: NSColor {
            switch self {
            case .good: .systemGreen
            case .neutral: .systemGray
            case .warning: .systemOrange
            case .critical: .systemRed
            case .question: .systemPurple
            }
        }
    }

    var symbol: String
    /// An app's icon, shown instead of the symbol.
    var image: NSImage?
    var title: String
    /// Short, beside the camera: "10%", "Hot".
    var value: String
    var detail: String
    var tone: Tone
    /// What the pill beside the notch says: the value, with a short time when there
    /// is one ("10% · 25m"). Nothing longer fits beside the camera.
    var short: String?
    var pillText: String { short ?? value }
    /// Stays until clicked.
    var sticky = false
    /// Has a Dismiss button, which hides it without opening the panel.
    var dismissible = false
    /// A button beside Dismiss. The alert is then a card, as the pill has no room for it.
    var button: Button?
    /// The buttons of an agent's question, in place of `button` and Dismiss.
    var choices: [String] = []
    /// From an agent: a card, whose title may take two lines.
    var isFromAgent = false
    let id = UUID()
    var needsCard: Bool { button != nil || isFromAgent }

    struct Button: Equatable {
        enum Action: Equatable {
            /// A web page, in the browser.
            case page(URL)
            case app(URL)
            /// Shown in Finder, never opened.
            case folder(URL)
            /// guBOX's Network page.
            case suspicious
        }

        var title: String
        var action: Action
    }

    /// Stays until the user picks a button.
    mutating func add(_ button: Button) {
        self.button = button
        sticky = true
        dismissible = true
    }

    static func agent(_ title: String, level: AlertLink.Level, source: String) -> NotchAlert {
        let symbol = switch level {
        case .none: "bell.fill"
        case .good: "checkmark.circle.fill"
        case .warning: "exclamationmark.circle.fill"
        case .critical: "exclamationmark.triangle.fill"
        }
        var alert = NotchAlert(symbol: symbol, title: title, value: "", detail: source, tone: level.tone)
        alert.isFromAgent = true
        alert.sticky = level == .critical
        alert.dismissible = level == .critical
        return alert
    }

    static func question(_ title: String, choices: [String], source: String) -> NotchAlert {
        var alert = NotchAlert(symbol: "questionmark.bubble.fill", title: title, value: "", detail: source, tone: .question)
        alert.isFromAgent = true
        alert.choices = choices
        alert.sticky = true
        alert.dismissible = true
        return alert
    }

    static func unsent(_ detail: String, folder: URL?) -> NotchAlert {
        var alert = NotchAlert(symbol: "exclamationmark.triangle.fill", title: L10n.Android.unsentAlert, value: "",
                               detail: detail, tone: .warning, short: L10n.Android.unsentShort)
        if let folder { alert.add(.init(title: L10n.Alerts.show, action: .folder(folder))) }
        alert.sticky = true
        alert.dismissible = true
        return alert
    }

    static func arrived(_ name: String, from phone: String, file: URL?) -> NotchAlert {
        var alert = NotchAlert(symbol: file == nil ? "doc.on.clipboard.fill" : "arrow.down.circle.fill", title: name, value: "",
                               detail: L10n.Android.arrivedFrom(phone), tone: .good, short: file == nil ? L10n.Android.textArrivedShort : L10n.Android.arrivedShort)
        if let file { alert.add(.init(title: L10n.Alerts.show, action: .folder(file))) }
        return alert
    }

    static func suspicious(app: String, server: String) -> NotchAlert {
        var alert = NotchAlert(symbol: "exclamationmark.triangle.fill", title: L10n.Alerts.suspicious, value: "",
                               detail: L10n.Alerts.suspiciousDetail(app, server), tone: .critical, short: L10n.Alerts.suspiciousShort)
        alert.add(.init(title: L10n.Alerts.show, action: .suspicious))
        return alert
    }
}

/// Watches the battery, heat, memory, CPU and the startup disk, and calls `onAlert`
/// when something is worth an alert. Battery, heat and memory are told by macOS when
/// they change; CPU and disk are looked at on a timer, only while their alert is on.
@MainActor
final class AlertMonitor {
    var onAlert: ((NotchAlert) -> Void)?

    private var settings: NotchAlertSettings
    private var powerSource: CFRunLoopSource?
    private var memorySource: DispatchSourceMemoryPressure?
    private var thermalObserver: NSObjectProtocol?
    private var cpuTimer: Timer?
    private var diskTimer: Timer?

    // What was seen last, so only changes raise alerts.
    private var battery: BatteryReader.Status?
    private var firedLevels: Set<Int> = []
    private var thermal = ProcessInfo.processInfo.thermalState
    private let cpuReader = CPUReader()
    private var busySince: Date?
    private var lastCPUAlert: Date?
    private var lastMemoryAlert: Date?
    private var diskAlerted = false

    /// How long CPU must stay high, and how long before the same alert comes back.
    private static let busyFor: TimeInterval = 60
    private static let quietFor: TimeInterval = 10 * 60

    init(settings: NotchAlertSettings) {
        self.settings = settings
        start()
    }

    func update(_ settings: NotchAlertSettings) {
        guard settings != self.settings else { return }
        self.settings = settings
        stop()
        start()
    }

    private func start() {
        battery = BatteryReader.read()
        if let battery { firedLevels = Set(settings.batteryLevels.filter { Int(battery.level * 100) <= $0 }) }
        if settings.batteryLow || settings.charger || settings.charged { watchPower() }
        if settings.hot { watchHeat() }
        if settings.memory { watchMemory() }
        if settings.cpu {
            _ = cpuReader.read()
            cpuTimer = repeating(every: 5) { [weak self] in self?.checkCPU() }
        }
        if settings.disk {
            diskTimer = repeating(every: 10 * 60) { [weak self] in self?.checkDisk() }
            DispatchQueue.main.asyncAfter(deadline: .now() + 30) { [weak self] in self?.checkDisk() }
        }
    }

    private func stop() {
        if let powerSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), powerSource, .defaultMode) }
        powerSource = nil
        memorySource?.cancel()
        memorySource = nil
        if let thermalObserver { NotificationCenter.default.removeObserver(thermalObserver) }
        thermalObserver = nil
        cpuTimer?.invalidate()
        diskTimer?.invalidate()
        cpuTimer = nil
        diskTimer = nil
        busySince = nil
    }

    private func repeating(every seconds: TimeInterval, _ work: @escaping @MainActor () -> Void) -> Timer {
        let timer = Timer(timeInterval: seconds, repeats: true) { _ in MainActor.assumeIsolated { work() } }
        timer.tolerance = seconds / 5
        RunLoop.main.add(timer, forMode: .common)
        return timer
    }

    /// Keep awake's chosen time, in seconds, ran out.
    static func keepAwakeEnded(length: Int) -> NotchAlert {
        NotchAlert(symbol: "cup.and.saucer", title: L10n.Alerts.awakeEnded, value: TimeChoice.label(seconds: length),
                   detail: L10n.Alerts.awakeDetail, tone: .warning, short: L10n.Alerts.awakeEndedShort,
                   sticky: true, dismissible: true)
    }

    /// What each kind of alert looks like, for the dashboard's preview.
    static func sample(_ kind: NotchAlertKind) -> NotchAlert {
        let battery = BatteryReader.read()
        let percent = battery.map { Int(($0.level * 100).rounded()) } ?? 64
        switch kind {
        case .timer:
            return NotchAlert(symbol: "timer", title: L10n.Alerts.timerDone, value: TimeChoice.label(seconds: 300),
                              detail: L10n.Alerts.timesUp, tone: .warning, short: L10n.Alerts.timerDone,
                              sticky: true, dismissible: true)
        case .keepAwake:
            return keepAwakeEnded(length: 900)
        case .batteryLow:
            return NotchAlert(symbol: "battery.0percent", title: L10n.Alerts.batteryLow, value: L10n.Alerts.percent(10),
                              detail: L10n.Alerts.timeLeft(duration(25)), tone: .critical,
                              short: withTime(L10n.Alerts.percent(10), 25))
        case .charger:
            return NotchAlert(symbol: "battery.100percent.bolt", title: L10n.Alerts.charging,
                              value: L10n.Alerts.percent(percent), detail: L10n.Alerts.fullIn(duration(48)), tone: .good,
                              short: withTime(L10n.Alerts.percent(percent), 48))
        case .charged:
            return NotchAlert(symbol: "battery.100percent", title: L10n.Alerts.charged, value: L10n.Alerts.percent(100),
                              detail: L10n.Alerts.fullyCharged, tone: .good)
        case .hot:
            return NotchAlert(symbol: "thermometer.high", title: L10n.Alerts.hot, value: L10n.Alerts.hotValue,
                              detail: L10n.Alerts.hotSerious, tone: .warning)
        case .cpu:
            return NotchAlert(symbol: "cpu", title: L10n.Alerts.cpu, value: L10n.Alerts.percent(92),
                              detail: L10n.Alerts.cpuApp("Xcode"), tone: .warning)
        case .memory:
            return NotchAlert(symbol: "memorychip", title: L10n.Alerts.memory, value: L10n.Alerts.memoryValue,
                              detail: L10n.Alerts.memoryDetail, tone: .warning)
        case .disk:
            return NotchAlert(symbol: "internaldrive", title: L10n.Alerts.disk, value: L10n.Alerts.gigabytes(8),
                              detail: L10n.Alerts.diskFree("Macintosh HD"), tone: .warning)
        }
    }

    // MARK: Battery

    private func watchPower() {
        let context = Unmanaged.passUnretained(self).toOpaque()
        guard let source = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else { return }
            let monitor = Unmanaged<AlertMonitor>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { monitor.powerChanged() }
        }, context)?.takeRetainedValue() else { return }
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode)
        powerSource = source
    }

    private func powerChanged() {
        guard let now = BatteryReader.read() else { return }
        let before = battery
        battery = now
        let percent = Int((now.level * 100).rounded())
        let value = L10n.Alerts.percent(percent)

        if let before, before.onPower != now.onPower, settings.charger {
            if now.onPower {
                let detail = now.minutesLeft.map { L10n.Alerts.fullIn(Self.duration($0)) } ?? L10n.Alerts.charging
                onAlert?(NotchAlert(symbol: "battery.100percent.bolt", title: L10n.Alerts.charging, value: value,
                                    detail: detail, tone: .good, short: Self.withTime(value, now.minutesLeft)))
            } else {
                let detail = now.minutesLeft.map { L10n.Alerts.timeLeft(Self.duration($0)) } ?? L10n.Alerts.onBattery
                onAlert?(NotchAlert(symbol: "powerplug", title: L10n.Alerts.onBattery, value: value,
                                    detail: detail, tone: .neutral, short: Self.withTime(value, now.minutesLeft)))
            }
        }
        if now.onPower {
            // Charging again: the levels can alert again on the next run down.
            firedLevels = Set(settings.batteryLevels.filter { percent <= $0 })
            if settings.charged, now.isCharged, before?.isCharged == false {
                onAlert?(NotchAlert(symbol: "battery.100percent", title: L10n.Alerts.charged, value: value,
                                    detail: L10n.Alerts.fullyCharged, tone: .good))
            }
            return
        }
        guard settings.batteryLow else { return }
        // The lowest level reached that has not alerted yet.
        let reached = settings.batteryLevels.filter { percent <= $0 && !firedLevels.contains($0) }
        guard let level = reached.min() else { return }
        firedLevels.formUnion(reached)
        let detail = now.minutesLeft.map { L10n.Alerts.timeLeft(Self.duration($0)) } ?? L10n.Alerts.batteryLow
        onAlert?(NotchAlert(symbol: level <= 10 ? "battery.0percent" : "battery.25percent", title: L10n.Alerts.batteryLow,
                            value: value, detail: detail, tone: .critical,
                            short: Self.withTime(value, now.minutesLeft), sticky: level <= 5))
    }

    /// "64% · 1h 10m", or the value alone without a time.
    static func withTime(_ value: String, _ minutes: Int?) -> String {
        guard let minutes else { return value }
        let time = minutes >= 60 ? L10n.Alerts.compactHoursMinutes(minutes / 60, minutes % 60) : L10n.Alerts.compactMinutes(minutes)
        return "\(value) · \(time)"
    }

    static func duration(_ minutes: Int) -> String {
        minutes >= 60 ? L10n.Alerts.hoursMinutes(minutes / 60, minutes % 60) : L10n.Alerts.minutes(minutes)
    }

    // MARK: Heat and memory

    private func watchHeat() {
        thermal = ProcessInfo.processInfo.thermalState
        thermalObserver = NotificationCenter.default.addObserver(
            forName: ProcessInfo.thermalStateDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.heatChanged() }
        }
    }

    private func heatChanged() {
        let now = ProcessInfo.processInfo.thermalState
        defer { thermal = now }
        guard now.rawValue > thermal.rawValue, now == .serious || now == .critical else { return }
        let critical = now == .critical
        onAlert?(NotchAlert(symbol: "thermometer.high", title: L10n.Alerts.hot, value: L10n.Alerts.hotValue,
                            detail: critical ? L10n.Alerts.hotCritical : L10n.Alerts.hotSerious,
                            tone: critical ? .critical : .warning, sticky: critical))
    }

    private func watchMemory() {
        let source = DispatchSource.makeMemoryPressureSource(eventMask: [.warning, .critical], queue: .main)
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.memoryPressed(critical: source.data.contains(.critical)) }
        }
        source.resume()
        memorySource = source
    }

    private func memoryPressed(critical: Bool) {
        if let lastMemoryAlert, Date().timeIntervalSince(lastMemoryAlert) < Self.quietFor { return }
        lastMemoryAlert = Date()
        onAlert?(NotchAlert(symbol: "memorychip", title: L10n.Alerts.memory, value: L10n.Alerts.memoryValue,
                            detail: L10n.Alerts.memoryDetail, tone: critical ? .critical : .warning))
    }

    // MARK: CPU

    private func checkCPU() {
        guard let usage = cpuReader.read() else { return }
        guard usage.total * 100 >= Double(settings.cpuPercent) else {
            busySince = nil
            return
        }
        let since = busySince ?? Date()
        busySince = since
        guard Date().timeIntervalSince(since) >= Self.busyFor else { return }
        if let lastCPUAlert, Date().timeIntervalSince(lastCPUAlert) < Self.quietFor { return }
        lastCPUAlert = Date()
        busySince = nil
        let percent = Int((usage.total * 100).rounded())
        // Which app is busiest: its CPU time over one second, measured only now.
        let first = Self.appTimes()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            MainActor.assumeIsolated {
                let second = Self.appTimes()
                let busiest = second.max { a, b in
                    (a.value.time &- (first[a.key]?.time ?? a.value.time)) < (b.value.time &- (first[b.key]?.time ?? b.value.time))
                }
                let detail = busiest.map { L10n.Alerts.cpuApp($0.value.name) } ?? L10n.Alerts.cpuNoApp
                self?.onAlert?(NotchAlert(symbol: "cpu", title: L10n.Alerts.cpu, value: L10n.Alerts.percent(percent),
                                          detail: detail, tone: .warning))
            }
        }
    }

    /// CPU time used so far by each running app, by process ID.
    private static func appTimes() -> [pid_t: (name: String, time: UInt64)] {
        var times: [pid_t: (name: String, time: UInt64)] = [:]
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy != .prohibited {
            var info = rusage_info_v2()
            let result = withUnsafeMutablePointer(to: &info) { pointer in
                pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                    proc_pid_rusage(app.processIdentifier, RUSAGE_INFO_V2, $0)
                }
            }
            guard result == 0 else { continue }
            times[app.processIdentifier] = (app.localizedName ?? "", info.ri_user_time &+ info.ri_system_time)
        }
        return times
    }

    // MARK: Disk

    private func checkDisk() {
        guard settings.disk else { return }
        let root = URL(fileURLWithPath: "/")
        guard let values = try? root.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeNameKey]),
              let free = values.volumeAvailableCapacityForImportantUsage else { return }
        let limit = Int64(settings.diskGB) * 1_000_000_000
        // Alert once until there is clearly room again.
        if free >= limit + 1_000_000_000 { diskAlerted = false }
        guard free < limit, !diskAlerted else { return }
        diskAlerted = true
        let gigabytes = Int((Double(free) / 1_000_000_000).rounded())
        onAlert?(NotchAlert(symbol: "internaldrive", title: L10n.Alerts.disk, value: L10n.Alerts.gigabytes(gigabytes),
                            detail: L10n.Alerts.diskFree(values.volumeName ?? "Macintosh HD"),
                            tone: free < limit / 2 ? .critical : .warning))
    }
}

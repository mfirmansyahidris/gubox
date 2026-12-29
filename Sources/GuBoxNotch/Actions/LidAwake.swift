import AppKit
import GuBoxCore
import GuBoxKit
import IOKit.ps
import IOKit.pwr_mgt

/// Keep awake's extra: the Mac also stays awake with its lid closed, while keep awake is on,
/// on battery too. Turning it on asks for an administrator's password once; after that it
/// follows keep awake until it is turned off or guBOX quits. Only the display goes off while
/// the lid is closed: with sleep disabled, macOS would leave it on.
@MainActor
final class LidAwake {
    enum State { case off, asking, on }

    static let isAvailable = LidReader.isClosed != nil

    private(set) var state = State.off { didSet { onChange?() } }
    var onChange: (() -> Void)?
    /// Keep awake is on. Applied a moment later: picking another time turns it off and on.
    var isNeeded = false {
        didSet { DispatchQueue.main.async { [weak self] in self?.apply() } }
    }

    private var helper: LidSleepSwitch?
    private var isApplied = false
    /// The charger is connected, for the warning under the switch. Known from the first time
    /// the switch shows; macOS tells when it changes.
    private(set) var isOnPower = true
    private var powerSource: CFRunLoopSource?
    /// Tells when the lid closes or opens, only while sleep is disabled.
    private var lidPort: IONotificationPortRef?
    private var lidNotification: io_object_t = 0
    private var wakeObserver: NSObjectProtocol?
    private var turnedDisplayOff = false

    /// Set while the power setting is changed, so that a power cut can't leave it on for good.
    private var leftOn: Bool {
        get { UserDefaults.standard.bool(forKey: "island.keepAwake.lidLeftOn") }
        set { UserDefaults.standard.set(newValue, forKey: "island.keepAwake.lidLeftOn") }
    }

    /// At launch: the Mac lost power while the setting was on, so it still is.
    func recover() {
        guard leftOn else { return }
        guard LidReader.sleepIsDisabled else { leftOn = false; return }
        LidPermission.restore.ask { [weak self] restored in
            if restored { self?.leftOn = false }
        }
    }

    func turnOn() {
        guard state == .off else { return }
        // Someone already set it by other means: nothing to change, now or at the end.
        if LidReader.sleepIsDisabled, !leftOn { state = .on; return }
        state = .asking
        guard let helper = LidSleepSwitch() else { state = .off; return }
        LidPermission.keepAwake(helper.id).ask { [weak self] allowed in
            helper.scriptReturned()
            guard let self, allowed else {
                helper.close()
                self?.state = .off
                return
            }
            self.helper = helper
            self.state = .on
            self.apply()
        }
    }

    func turnOff() {
        guard state == .on else { return }
        state = .off
        apply()
        helper?.close()
        helper = nil
    }

    private func apply() {
        guard let helper else { return }
        let wanted = state == .on && isNeeded
        guard wanted != isApplied else { return }
        isApplied = wanted
        if wanted { leftOn = true }
        helper.set(wanted)
        if wanted { watchLid() } else { stopWatchingLid() }
        confirm(wanted, tries: 15)
    }

    /// The change takes a moment. Looks until it is there.
    private func confirm(_ wanted: Bool, tries: Int) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
            guard let self, self.isApplied == wanted else { return }
            if LidReader.sleepIsDisabled == wanted {
                guard !wanted else { return }
                self.leftOn = false
                self.sleepIfClosed()
            } else if tries > 0 {
                self.confirm(wanted, tries: tries - 1)
            } else if wanted {
                self.turnOff()
            }
        }
    }

    /// macOS only looks at the lid as it closes, so a Mac that is closed by now needs telling.
    private func sleepIfClosed() {
        guard LidReader.isClosed == true else { return }
        // With a display and the charger, macOS itself keeps running with the lid closed.
        guard !(Self.hasOtherDisplay && Self.readPower()) else { return }
        let port = IOPMFindPowerManagement(mach_port_t(MACH_PORT_NULL))
        guard port != 0 else { return }
        IOPMSleepSystem(port)
        IOServiceClose(port)
    }

    private static var hasOtherDisplay: Bool {
        NSScreen.screens.contains { screen in
            let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
            return id.map { CGDisplayIsBuiltin($0) == 0 } ?? false
        }
    }

    // MARK: Display

    private func watchLid() {
        guard lidPort == nil, let port = IONotificationPortCreate(kIOMainPortDefault) else { return }
        lidPort = port
        IONotificationPortSetDispatchQueue(port, .main)
        let root = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        defer { IOObjectRelease(root) }
        let context = Unmanaged.passUnretained(self).toOpaque()
        IOServiceAddInterestNotification(port, root, kIOGeneralInterest, { context, _, message, _ in
            // kIOPMMessageClamshellStateChange, a macro that Swift doesn't see.
            guard message == 0xE003_4100, let context else { return }
            let lid = Unmanaged<LidAwake>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { lid.lidMoved() }
        }, context, &lidNotification)
        // Something else, such as a mouse, turned the display on again.
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { [weak self] _ in
            // The lid may be opening: by then it is known.
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self?.lidMoved() }
        }
        lidMoved()
    }

    private func stopWatchingLid() {
        if lidNotification != 0 { IOObjectRelease(lidNotification) }
        lidNotification = 0
        if let lidPort { IONotificationPortDestroy(lidPort) }
        lidPort = nil
        if let wakeObserver { NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver) }
        wakeObserver = nil
        turnedDisplayOff = false
    }

    private func lidMoved() {
        guard lidPort != nil else { return }
        if LidReader.isClosed == true {
            // Another display may be in use with the lid closed.
            guard !Self.hasOtherDisplay else { return }
            turnedDisplayOff = true
            // Goes off at once, also while keep awake or a video holds it on.
            let process = Process()
            process.executableURL = URL(filePath: "/usr/bin/pmset")
            process.arguments = ["displaysleepnow"]
            try? process.run()
        } else if turnedDisplayOff {
            turnedDisplayOff = false
            var activity: IOPMAssertionID = 0
            IOPMAssertionDeclareUserActivity("guBOX Notch: lid opened" as CFString, kIOPMUserActiveLocal, &activity)
            IOPMAssertionRelease(activity)
        }
    }

    // MARK: Charger

    func watchPower() {
        guard powerSource == nil else { return }
        isOnPower = Self.readPower()
        let context = Unmanaged.passUnretained(self).toOpaque()
        guard let source = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else { return }
            let lid = Unmanaged<LidAwake>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { lid.powerChanged() }
        }, context)?.takeRetainedValue() else { return }
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode)
        powerSource = source
    }

    private func powerChanged() {
        let isOnPower = Self.readPower()
        guard isOnPower != self.isOnPower else { return }
        self.isOnPower = isOnPower
        onChange?()
    }

    private static func readPower() -> Bool { BatteryReader.read()?.onPower ?? true }
}

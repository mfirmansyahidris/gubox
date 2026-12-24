import AppKit
import GuBoxCore
import GuBoxKit
import IOKit.ps
import IOKit.pwr_mgt

/// Keep awake's extra: the Mac also stays awake with its lid closed, while keep awake is on
/// and the charger is connected. Turning it on asks for an administrator's password once;
/// after that it follows keep awake and the charger until it is turned off or guBOX quits.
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
    private var powerSource: CFRunLoopSource?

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
        if !isOnPower { warnAboutPower() }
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
            self.watchPower()
            self.apply()
        }
    }

    /// Says that it works only with the charger. It can be turned on before that, and starts
    /// once the charger is connected.
    private func warnAboutPower() {
        let alert = NSAlert()
        alert.messageText = L10n.Island.awakeLidNoPower
        alert.informativeText = L10n.Island.awakeLidNoPowerDetail
        // Over the open panel, which is above the usual level of a dialog. Once it runs, as
        // `runModal` sets that level.
        RunLoop.main.perform(inModes: [.modalPanel]) {
            MainActor.assumeIsolated { alert.window.level = NSWindow.Level(NSWindow.Level.statusBar.rawValue + 1) }
        }
        NSApp.activate()
        alert.runModal()
    }

    func turnOff() {
        guard state == .on else { return }
        state = .off
        if let powerSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), powerSource, .defaultMode) }
        powerSource = nil
        apply()
        helper?.close()
        helper = nil
    }

    private var isOnPower: Bool { BatteryReader.read()?.onPower ?? false }

    private func apply() {
        guard let helper else { return }
        let wanted = state == .on && isNeeded && isOnPower
        guard wanted != isApplied else { return }
        isApplied = wanted
        if wanted { leftOn = true }
        helper.set(wanted)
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
        let hasDisplay = NSScreen.screens.contains { screen in
            let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
            return id.map { CGDisplayIsBuiltin($0) == 0 } ?? false
        }
        guard !(hasDisplay && isOnPower) else { return }
        let port = IOPMFindPowerManagement(mach_port_t(MACH_PORT_NULL))
        guard port != 0 else { return }
        IOPMSleepSystem(port)
        IOServiceClose(port)
    }

    private func watchPower() {
        let context = Unmanaged.passUnretained(self).toOpaque()
        guard let source = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else { return }
            let lid = Unmanaged<LidAwake>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { lid.apply() }
        }, context)?.takeRetainedValue() else { return }
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode)
        powerSource = source
    }
}

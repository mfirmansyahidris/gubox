import AppKit
import GuBoxKit

/// The island grows out of the notch: round buttons along the top, then tabs, each
/// filling the rest. It opens on a click on the notch or when the pointer rests there
/// (a setting), and with ⌃`; it closes when focus moves elsewhere.
///
/// The content keeps its final size the whole time; only the black shape that clips it
/// and the light along its edge animate, so nothing is laid out again mid-animation.
@MainActor
final class IslandController: NSObject, NSWindowDelegate {
    var settings: IslandSettings {
        didSet {
            guard settings != oldValue else { return }
            settingsChanged(from: oldValue)
        }
    }

    /// The transparent windows over the notch (or the menu bar's middle), one per screen
    /// the island can open on, by display.
    private var hits: [CGDirectDisplayID: (window: NSPanel, view: NotchHoverView)] = [:]
    /// The screen the island last opened on, while it is one it can use.
    private var activeScreenID: CGDirectDisplayID?
    private var panel: IslandPanel?
    private var shape: CAShapeLayer?
    private var light: IslandLight?
    /// Everything under the notch; it fades in once the shape has landed.
    private var body: NSView?
    private var band: TabIconBand?
    private var contentHost: NSView?
    private var pill: LivePill?
    /// Battery, heat, CPU, memory and disk alerts, and the shape that shows them.
    private var alertMonitor: AlertMonitor?
    private var banner: AlertBanner?
    /// Asks what to do with the features when the dashboard goes to the Trash.
    private let removal = RemovalNotice()
    /// Each tab's view, made the first time it shows. Survives rebuilding the panel, so a
    /// settings change keeps the shell session, the note and the shelf.
    private var contents: [IslandTabKind: IslandContent] = [:]
    private var selectedTab: IslandTabKind?
    /// Something new happened in this tab since the user last left it: the island opens
    /// on it, until the user picks another tab.
    private var pendingTab: IslandTabKind?
    private var keyMonitor: Any?
    /// Watches for files being dragged anywhere, so the notch can take them.
    private var dragMonitor: Any?
    private var dragCount = NSPasteboard(name: .drag).changeCount
    private var catchingDrag = false
    private let actions = IslandActions()
    private let clipboard = ClipboardWatcher()
    private var hinting = false
    /// Opening and not yet landed, for the hover trigger's "left too soon".
    private var isOpening = false
    private var leftWhileOpening = false
    private var openingID = 0
    /// Whether the closed shape includes the live pill, as last laid out.
    private var showedLive = false
    private var hintEnding = false
    /// Whether the current notch window takes clicks.
    private var hitTakesClicks = false
    private var takesClicks: Bool { settings.trigger == .click }
    private var previousApp: NSRunningApplication?
    private let hotKey = HotKey()
    private var isOpen = false
    /// A settings change arrived while open; the panel is rebuilt once it closes.
    private var needsRebuild = false
    /// The notch in screen coordinates.
    private var notch = NSRect.zero
    /// The panel's middle in screen coordinates: the notch's, or less far out when the open
    /// island would not fit on the screen there.
    private var middle: CGFloat = 0
    /// The notch is being moved along the top of the screen, and shows where it is.
    private var isPlacing = false
    private var placing: DispatchWorkItem?

    /// The open island's size now: the window as set, or what the Features tab needs.
    private var islandSize = NSSize(width: 760, height: 380)
    /// The island's size for every tab but Features.
    private var normalSize = NSSize(width: 760, height: 380)
    /// Room for the island at its largest; the shapes hang from its top centre.
    private var canvas = NSSize(width: 760, height: 380)
    /// The tab the user picked last; the island opens on it.
    private static let lastTabKey = "island.lastTab"
    /// The tabs the island opens on again; picking another leaves the last of these.
    private static let rememberedTabs: Set<IslandTabKind> = [.terminal, .snippets, .shelf, .features]
    /// Before any tab was remembered: the terminal or Features, whichever was picked last.
    private static let homeTabKey = "island.homeTab"
    /// Room around the island so the light along its sides and bottom is not cut off.
    /// Clear room round the island in its window: the light's glow, and the island's
    /// spring going past its size, are drawn there.
    private let margin = NotchGeometry.panelMargin

    init(settings: IslandSettings) {
        self.settings = settings
        super.init()
    }

    func start() {
        actions.onChange = { [weak self] in self?.actionsChanged() }
        actions.lid.onChange = { [weak self] in self?.lidChanged() }
        actions.lid.recover()
        actions.onTimerFinished = { [weak self] in
            self?.noteActivity(in: .timer)
            self?.timerFinished()
        }
        ActionControls.onPresent = { [weak self] in
            guard let self, self.isOpen else { return }
            self.presentsNext = true
            self.close()
        }
        ScreenAccess.onAllowed = { [weak self] in
            // Otherwise the recorder's controls offer it.
            if self?.isInUse == false { GuBoxProcess.reopen() }
        }
        ActionControls.onRecord = { [weak self] source, quality, sound in
            guard let self, self.isOpen else { return }
            self.recordsNext = (source, quality, sound)
            self.close()
        }
        actions.recorder.onChange = { [weak self] in self?.actions.recorderChanged() }
        actions.recorder.onEnd = { [weak self] file in self?.recordingEnded(file) }
        keepCutShortRecordings()
        presenter.closedNotch = { [weak self] in self?.closedRect ?? .zero }
        presenter.onEnd = { [weak self] in
            self?.updatePill()
            self?.showQuestion()
        }
        actions.onKeepAwakeFinished = { [weak self] in self?.keepAwakeFinished() }
        installHitWindow()
        updateHotKey()
        updateClipboard()
        updateDragWatch()
        applyTimeChoices()
        updateAlerts()
        startAgentDesk()
        startRemovalNotice()
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated { [weak self] in self?.screenChanged() }
        }
    }

    @objc func toggle() {
        guard settings.isEnabled else { return }
        isOpen ? close() : open()
    }

    /// A click on the closed notch. It unlocks the keyboard or stops a recording first; otherwise it opens the island.
    @objc private func notchClicked() {
        if isOpen {
            toggle()
        } else if actions.keyboardLockedUntil != nil {
            actions.unlockKeyboard()
        } else if actions.recorder.isOn {
            actions.recorder.stop()
        } else {
            toggle()
        }
    }

    // MARK: Screens

    /// The screens the island can open on.
    private var targetScreens: [NSScreen] {
        switch settings.screen {
        case .notched: [NotchGeometry.screen].compactMap { $0 }
        case .main: [NSScreen.screens.first].compactMap { $0 }
        case .cursor: NSScreen.screens
        }
    }

    /// The screen the island uses now: the one it last opened on, else one with a notch.
    private var activeScreen: NSScreen? {
        let screens = targetScreens
        if let activeScreenID, let screen = screens.first(where: { $0.displayID == activeScreenID }) {
            return screen
        }
        return screens.first { NotchGeometry.detectedSize(on: $0) != nil } ?? screens.first
    }

    /// With the island following the pointer: moves it to the pointer's screen before it
    /// shows. A hint still going out on the old screen is put out at once.
    private func followPointer() {
        guard settings.screen == .cursor, !isOpen else { return }
        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }),
              screen.displayID != activeScreen?.displayID else { return }
        if hinting {
            hinting = false
            hintEnding = false
            light?.hide()
            panel?.orderOut(nil)
        }
        activeScreenID = screen.displayID
        pill?.orderOut(nil)
        pill = nil
        discardPanel()
        installHitWindow()
    }

    // MARK: Settings

    private func settingsChanged(from old: IslandSettings) {
        if !settings.isEnabled, isOpen { close() }
        if settings.position != old.position { showPlace() }
        if !settings.isEnabled || !settings.isActive(.present) { presenter.end(animated: false) }
        if !settings.isEnabled || !settings.isActive(.recorder) {
            recordPicker.cancel()
            actions.recorder.stop()
        }
        installHitWindow()
        hits.values.forEach { configure($0.view) }
        updateHotKey()
        updateClipboard()
        updateDragWatch()
        (contents[.terminal] as? TerminalContent)?.apply(settings)
        (contents[.shelf] as? ShelfContent)?.mode = settings.shelfMode
        (contents[.mirror] as? MirrorContent)?.camera = settings.mirrorCamera
        applyTimeChoices()
        updateAlerts()
        if settings.position != old.position { removal.placeAgain() }
        if settings.alerts != old.alerts || settings.position != old.position || settings.color != old.color || settings.bottomRadius != old.bottomRadius
            || settings.curvedTop != old.curvedTop || settings.screen != old.screen {
            dropBanner()
        }
        if settings.items != old.items || settings.color != old.color || settings.featuresColumns != old.featuresColumns {
            contents[.features]?.didHide()
            contents[.features]?.view.removeFromSuperview()
            contents[.features] = nil
        }
        // A feature switched off lets go of what it holds.
        for kind in contents.keys where !settings.isActive(kind) {
            contents[kind]?.didHide()
            (contents[kind] as? TerminalContent)?.stop()
            contents[kind]?.view.removeFromSuperview()
            contents[kind] = nil
        }
        updatePill()
        if isOpen {
            needsRebuild = true
        } else {
            discardPanel()
        }
    }

    private func screenChanged() {
        presenter.end(animated: false)
        recordPicker.cancel()
        installHitWindow()
        dropBanner()
        removal.placeAgain()
        if !isOpen {
            pill?.orderOut(nil)
            pill = nil
            discardPanel()
            updatePill()
        }
    }

    private func updateHotKey() {
        if settings.isEnabled, settings.hotkeyEnabled {
            hotKey.register { [weak self] in self?.toggle() }
        } else {
            hotKey.unregister()
        }
    }

    /// Clipboard history watches the clipboard only while its tab is on.
    private func updateClipboard() {
        if settings.isEnabled, settings.isActive(.clipboard) {
            clipboard.start()
        } else {
            clipboard.stop()
            clipboard.clear()
        }
    }

    /// The times keep awake and the timer offer, as set in guBOX.
    private func applyTimeChoices() {
        ActionControls.keepAwakeChoices = settings.keepAwakeMinutes
        ActionControls.timerChoices = settings.timerSeconds
        actions.keepAwakeWarning = settings.keepAwakeWarning
    }

    // MARK: Files dragged to the notch

    /// Without the click trigger the notch lets the pointer through, drags included. While
    /// files are being dragged it takes them instead.
    private func updateDragWatch() {
        let wanted = settings.isEnabled && settings.isActive(.shelf) && !takesClicks
        if wanted, dragMonitor == nil {
            dragMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDragged, .leftMouseUp]) { [weak self] event in
                MainActor.assumeIsolated { self?.watchDrag(event) }
            }
        } else if !wanted, let monitor = dragMonitor {
            NSEvent.removeMonitor(monitor)
            dragMonitor = nil
        }
    }

    private func watchDrag(_ event: NSEvent) {
        if event.type == .leftMouseUp {
            guard catchingDrag else { return }
            catchingDrag = false
            // A window can't go back to letting the pointer through: new ones, once the
            // drop has landed.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                guard let self, !self.catchingDrag else { return }
                self.removeHitWindows()
                self.installHitWindow()
            }
            return
        }
        guard !catchingDrag else { return }
        // A new drag puts something new on the drag pasteboard: one look per drag.
        let board = NSPasteboard(name: .drag)
        guard board.changeCount != dragCount else { return }
        dragCount = board.changeCount
        guard board.canReadObject(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) else { return }
        catchingDrag = true
        hits.values.forEach { $0.window.ignoresMouseEvents = false }
    }

    private func configure(_ view: NotchHoverView?) {
        view?.delay = settings.hoverDelay
        view?.opensOnHover = settings.trigger == .hover
        view?.hints = settings.trigger == .click && settings.hoverHint && settings.lightEnabled
        view?.acceptsFiles = settings.isActive(.shelf)
    }

    // MARK: Geometry, in the island's own coordinates (origin bottom left)

    /// The island's closed shape on screen: the notch, widened by the live pill's wings
    /// while something shows beside it. The light and the opening start from
    /// it, and the pointer and clicks are taken over all of it.
    private var closedRect: NSRect {
        guard settings.isEnabled, actions.live != nil else { return notch }
        return notch.insetBy(dx: -LivePill.wing, dy: 0).moved(into: roomBesideNotch)
    }

    /// The camera, when the notch was moved away from it.
    private var cameraLeft: NSRect? {
        activeScreen.flatMap { NotchGeometry.cameraLeft(by: notch, on: $0) }
    }

    /// Where what shows in the notch's row can be.
    private var roomBesideNotch: ClosedRange<CGFloat> {
        NotchGeometry.room(beside: notch, on: activeScreen?.frame ?? notch, avoiding: cameraLeft)
    }

    private var notchShape: NSRect {
        let closed = closedRect
        return NSRect(x: canvas.width / 2 + closed.minX - middle, y: canvas.height - closed.height,
                      width: closed.width, height: closed.height)
    }

    /// The notch widened to the island's width, still one notch high.
    private var wideShape: NSRect {
        NSRect(x: (canvas.width - islandSize.width) / 2, y: canvas.height - notch.height,
               width: islandSize.width, height: notch.height)
    }

    /// The open island at its current size, hanging from the top of the canvas.
    private var fullShape: NSRect {
        NSRect(x: (canvas.width - islandSize.width) / 2, y: canvas.height - islandSize.height,
               width: islandSize.width, height: islandSize.height)
    }

    private var notchRadius: CGFloat { settings.bottomRadius }
    private var openRadius: CGFloat { max(settings.bottomRadius * 1.6, 14) }

    /// The curved top corners' size: none when they are square.
    private var ear: CGFloat { settings.curvedTop ? IslandLight.ear : 0 }

    /// Rounded bottom corners; top corners that meet the screen edge square, or curve out
    /// into it as the notch's do. Always the same elements, so shapes morph into each other.
    private func path(_ rect: NSRect, radius: CGFloat) -> CGPath {
        // Up to the full height, so a shape as tall as its radius is a half circle.
        let r = min(radius, rect.height, rect.width / 2)
        let e = IslandLight.earSize(ear, height: rect.height, radius: r)
        let path = CGMutablePath()
        path.move(to: CGPoint(x: rect.minX - e, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.maxX + e, y: rect.maxY))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.maxY - e), control: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + r))
        path.addArc(tangent1End: CGPoint(x: rect.maxX, y: rect.minY), tangent2End: CGPoint(x: rect.maxX - r, y: rect.minY), radius: r)
        path.addLine(to: CGPoint(x: rect.minX + r, y: rect.minY))
        path.addArc(tangent1End: CGPoint(x: rect.minX, y: rect.minY), tangent2End: CGPoint(x: rect.minX, y: rect.minY + r), radius: r)
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY - e))
        path.addQuadCurve(to: CGPoint(x: rect.minX - e, y: rect.maxY), control: CGPoint(x: rect.minX, y: rect.maxY))
        path.closeSubpath()
        return path
    }

    /// Moves the shape and the light to `rect`, animated.
    private func morph(to rect: NSRect, radius: CGFloat, duration: CFTimeInterval, spring: Bool,
                       completion: (@MainActor () -> Void)? = nil) {
        guard let shape else { completion?(); return }
        CATransaction.begin()
        CATransaction.setCompletionBlock { MainActor.assumeIsolated { completion?() } }
        let animation: CABasicAnimation
        if spring {
            animation = NotchOutline.spring(pace: pace)
        } else {
            animation = CABasicAnimation(keyPath: "path")
            animation.duration = duration * pace
            animation.timingFunction = CAMediaTimingFunction(controlPoints: 0.4, 0, 0.2, 1)
        }
        var targets: [(CAShapeLayer, CGPath)] = [(shape, path(rect, radius: radius))]
        targets += light?.paths(for: rect, radius: radius) ?? []
        for (layer, newPath) in targets {
            let layerAnimation = animation.copy() as! CABasicAnimation
            layerAnimation.fromValue = layer.presentation()?.path ?? layer.path
            layerAnimation.toValue = newPath
            layer.path = newPath
            layer.add(layerAnimation, forKey: "morph")
        }
        CATransaction.commit()
    }

    private var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    private var animation: IslandAnimation { reduceMotion ? .fade : settings.openAnimation }

    /// The animation duration setting: every duration below is multiplied by it.
    private var pace: Double { settings.animationPace }

    /// Shows the light's intro on `rect`, or goes straight on when the light is off.
    /// `skip`: the light is already on (the hint), so it only takes the new shape.
    private func lightIntro(on rect: NSRect, radius: CGFloat, reverse: Bool = false, skip: Bool = false,
                            then next: @escaping @MainActor () -> Void) {
        guard settings.lightEnabled, !reduceMotion, let light else { next(); return }
        if skip {
            light.place(rect, radius: radius)
            light.lightWholeEdge()
            next()
            return
        }
        light.intro(on: rect, radius: radius, reverse: reverse, completion: next)
    }

    /// The light runs down the island's sides to the bottom centre (or back up with
    /// `reverse`), then fades; nothing when the light is off.
    private func lightSweep(on rect: NSRect, reverse: Bool = false, duration: CFTimeInterval, fadesAfter: Bool = true) {
        guard settings.lightEnabled, !reduceMotion, let light else { return }
        light.sweep(on: rect, reverse: reverse, duration: duration) { [weak self] in
            guard let self, fadesAfter, self.isOpen != reverse else { return }
            self.after(0.08) { self.light?.fade(to: 0, duration: 0.35) }
        }
    }

    // MARK: Presenting

    private let presenter = PresentController()
    /// Present was picked: its tools show once the panel has closed.
    private var presentsNext = false

    private func startPresenting() {
        guard settings.isEnabled, let screen = activeScreen else { return }
        dropBanner()
        presenter.start(on: screen, notch: notch,
                        color: settings.color.nsColor, radius: notchRadius, ear: ear, pace: pace)
        updatePill()
    }

    // MARK: Recording the screen

    /// A recording was started: it begins once the panel has closed, so it is not in it.
    private var recordsNext: (source: RecordSource, quality: RecordQuality, sound: RecordSound)?
    private let recordPicker = RecordPicker()
    /// Called when a recording has ended while guBOX Notch is quitting.
    private var afterRecording: (() -> Void)?

    private func startRecording(_ source: RecordSource, _ quality: RecordQuality, _ sound: RecordSound) {
        if source == .screen {
            if let screen = activeScreen { actions.recorder.start(.screen(screen), quality: quality, sound: sound) }
        } else {
            recordPicker.start(source) { [weak self] target in self?.actions.recorder.start(target, quality: quality, sound: sound) }
        }
    }

    /// Something would end or start over if guBOX Notch was opened again.
    private var isInUse: Bool {
        actions.keepsAwake || actions.timerIsSet || actions.stopwatchIsSet || actions.keyboardLockedUntil != nil
            || actions.recorder.isOn || (contents[.terminal] as? TerminalContent)?.isBusy == true
    }

    /// Ends a recording before guBOX Notch quits. False when there is none.
    func endRecording(then done: @escaping () -> Void) -> Bool {
        guard actions.recorder.isOn else { return false }
        afterRecording = done
        actions.recorder.stop()
        return true
    }

    private func recordingEnded(_ file: URL?) {
        guard let file else {
            showAlert(NotchAlert(symbol: "record.circle", title: L10n.Recorder.failed, value: "",
                                 detail: L10n.Recorder.failedDetail, tone: .warning, short: L10n.Recorder.failed))
            afterRecording?()
            return
        }
        guard settings.isActive(.shelf) else {
            showInMovies(file)
            afterRecording?()
            return
        }
        guard let shelf = content(for: .shelf) as? ShelfContent else { return }
        if afterRecording == nil, settings.isEnabled, !presenter.isActive {
            Task { await bring(file, to: shelf) }
        } else {
            shelf.add([file])
            afterRecording?()
        }
    }

    /// The recording's picture, on its way to the shelf.
    private var flight: FileFlight?

    /// The shelf opens, and the recording flies into it from the corner of the screen.
    private func bring(_ file: URL, to shelf: ShelfContent) async {
        let picture = reduceMotion ? nil : await FileFlight.picture(of: file)
        followPointer()
        guard let picture, let screen = activeScreen else {
            shelf.add([file])
            openShelf()
            return
        }
        shelf.arriving = file
        shelf.add([file])
        let flight = FileFlight(picture, on: screen)
        self.flight = flight
        openShelf()
        // The island opens first, and inside Features the shelf's circle after it.
        let opening = holder(of: .shelf) == .features ? 1.7 : 1.1
        try? await Task.sleep(for: .seconds(opening * pace))
        if isOpen, let place = shelf.arrivingPlace { await flight.land(on: place) }
        shelf.arrived()
        flight.vanish()
        self.flight = nil
    }

    /// Without the shelf: in the Movies folder, shown in Finder.
    private func showInMovies(_ file: URL) {
        let movies = FileManager.default.urls(for: .moviesDirectory, in: .userDomainMask)[0]
        let target = movies.appendingPathComponent(file.lastPathComponent)
        let isThere = (try? FileManager.default.moveItem(at: file, to: target)) != nil
        NSWorkspace.shared.activateFileViewerSelecting([isThere ? target : file])
    }

    /// What was being recorded when guBOX Notch or the Mac stopped goes on the shelf.
    private func keepCutShortRecordings() {
        Task {
            let files = await ScreenRecorder.cutShort()
            if !files.isEmpty { (content(for: .shelf) as? ShelfContent)?.add(files) }
        }
    }

    // MARK: Open and close

    func open() {
        guard !isOpen, !presenter.isActive, !recordPicker.isActive, !removal.isShowing else { return }
        presentsNext = false
        recordsNext = nil
        banner?.hide()
        stopChime()
        followPointer()
        guard let screen = activeScreen else { return }
        isOpen = true
        let panel = self.panel ?? makePanel(on: screen)
        self.panel = panel
        previousApp = NSWorkspace.shared.frontmostApplication
        setContent(alpha: 0, duration: 0)
        panel.alphaValue = 1
        panel.contentView?.layer?.sublayerTransform = CATransform3DIdentity
        // Zoom starts as a small half circle under the top edge, in place before the
        // window shows: its first frame on screen is never the whole island.
        if animation == .zoom, !reduceMotion {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            shape?.path = path(seedShape, radius: seedRadius)
            // The light grows from the same start as the shape.
            light?.place(seedShape, radius: seedRadius)
            CATransaction.commit()
            CATransaction.flush()
        }
        // Opened by a click while the hint lights the notch: carry on from that light
        // instead of starting the light's intro again.
        let litByHint = hinting
        if !litByHint { light?.hide() }
        // The colour shows once the light has run round the notch (grow), or at once.
        let lightFirst = (animation == .grow || animation == .zoom) && settings.lightEnabled && !reduceMotion
        if litByHint {
            fadeShape(to: 1, duration: 0.15)
        } else {
            fadeShape(to: lightFirst ? 0 : 1, duration: 0)
        }
        panel.orderFrontRegardless()
        panel.makeKey()
        NSApp.activate()
        hinting = false
        hintEnding = false
        pill?.orderOut(nil)
        refreshMarks()
        if let kind = openingTab { show(kind, animated: false) }
        startKeyMonitor()
        openingID += 1
        isOpening = true
        leftWhileOpening = false
        let id = openingID
        let landing: TimeInterval = switch animation {
        case .grow: (litByHint ? 0 : 0.35) + 0.16 + 0.4
        case .zoom: (litByHint ? 0 : 0.35) + 0.4
        case .fade: 0.25
        }
        after(landing) { [weak self] in self?.openingSettled(id) }

        switch animation {
        case .grow:
            // Light on the notch, widen, drop with a spring; the text and the light
            // settle as it lands.
            shape?.path = path(notchShape, radius: notchRadius)
            lightIntro(on: notchShape, radius: notchRadius, skip: litByHint) { [weak self] in
                guard let self, self.isOpen else { return }
                self.light?.lightWholeEdge()
                if lightFirst, !litByHint { self.fadeShape(to: 1, duration: 0.2) }
                self.morph(to: self.wideShape, radius: self.notchRadius, duration: 0.16, spring: false) {
                    guard self.isOpen else { return }
                    // As it drops, the light runs down both sides to the bottom centre.
                    self.morph(to: self.fullShape, radius: self.openRadius, duration: 0, spring: true)
                    self.lightSweep(on: self.fullShape, duration: 0.5)
                    self.after(0.18) { self.setContent(alpha: 1, duration: 0.15) }
                }
            }
        case .zoom:
            // Light round the start shape (the notch) first, as Grow does; then it springs
            // open to the whole island with the whole edge lit, uncovering what is inside,
            // which stays in place and shows as it lands. The light fades once it has
            // settled.
            shape?.path = path(seedShape, radius: seedRadius)
            lightIntro(on: seedShape, radius: seedRadius, skip: litByHint) { [weak self] in
                guard let self, self.isOpen else { return }
                self.light?.lightWholeEdge()
                if lightFirst, !litByHint { self.fadeShape(to: 1, duration: 0.2) }
                self.morph(to: self.fullShape, radius: self.openRadius, duration: 0, spring: true)
                self.after(0.22) { self.setContent(alpha: 1, duration: 0.15) }
                self.after(Self.springSettles) {
                    guard self.isOpen, self.openingID == id else { return }
                    self.light?.fade(to: 0, duration: 0.35)
                }
            }
        case .fade:
            // Reduce Motion: the island only fades in.
            shape?.path = path(fullShape, radius: openRadius)
            light?.place(fullShape, radius: openRadius)
            panel.alphaValue = 0
            NSAnimationContext.runAnimationGroup { $0.duration = 0.2 * self.pace; panel.animator().alphaValue = 1 }
            setContent(alpha: 1, duration: 0.2)
            lightSweep(on: fullShape, duration: 0.45)
        }
    }

    /// Plays the opening in reverse. `restoreFocus`: false when the user already moved
    /// focus somewhere else.
    func close(restoreFocus: Bool = true) {
        guard isOpen else { return }
        isOpen = false
        // Closed before it landed: the shape and the light go back from where they are.
        let wasOpening = isOpening
        isOpening = false
        leftWhileOpening = false
        if restoreFocus, let previousApp, previousApp != NSRunningApplication.current {
            previousApp.activate()
        }
        if !wasOpening { light?.place(fullShape, radius: openRadius) }
        setContent(alpha: 0, duration: 0.1)

        if wasOpening, animation == .grow || animation == .zoom {
            // Left before it landed: straight back to the start from where it is, without
            // widening first; then the colour fades and the light goes back in.
            let start = animation == .zoom ? seedShape : notchShape
            let startRadius = animation == .zoom ? seedRadius : notchRadius
            light?.lightWholeEdge()
            morph(to: start, radius: startRadius, duration: 0.18, spring: false) { [weak self] in
                guard let self, !self.isOpen else { return }
                if self.presentsNext { self.finishClosing(); return }
                self.fadeAway(0.15) {
                    guard !self.isOpen else { return }
                    self.lightIntro(on: start, radius: startRadius, reverse: true) {
                        self.finishClosing()
                    }
                }
            }
            return
        }

        switch animation {
        case .grow:
            // The light runs back up from the bottom centre as the island rises.
            lightSweep(on: fullShape, reverse: true, duration: 0.22)
            morph(to: wideShape, radius: notchRadius, duration: 0.22, spring: false) { [weak self] in
                guard let self, !self.isOpen else { return }
                if self.settings.lightEnabled, !self.reduceMotion { self.light?.lightWholeEdge() }
                self.morph(to: self.notchShape, radius: self.notchRadius, duration: 0.16, spring: false) {
                    guard !self.isOpen else { return }
                    // The colour fades first, then the light goes back in round the notch.
                    if self.presentsNext { self.finishClosing(); return }
                    self.fadeAway(0.18) {
                        guard !self.isOpen else { return }
                        self.lightIntro(on: self.notchShape, radius: self.notchRadius, reverse: true) {
                            self.finishClosing()
                        }
                    }
                }
            }
        case .zoom:
            // Opening in reverse: the light runs back up as the island shrinks into its
            // start, then the colour fades and the light goes back in round it.
            lightSweep(on: fullShape, reverse: true, duration: 0.22)
            morph(to: seedShape, radius: seedRadius, duration: 0.24, spring: false) { [weak self] in
                guard let self, !self.isOpen else { return }
                if self.settings.lightEnabled, !self.reduceMotion { self.light?.lightWholeEdge() }
                if self.presentsNext { self.finishClosing(); return }
                self.fadeAway(0.18) {
                    guard !self.isOpen else { return }
                    self.lightIntro(on: self.seedShape, radius: self.seedRadius, reverse: true) {
                        self.finishClosing()
                    }
                }
            }
        case .fade:
            lightSweep(on: fullShape, reverse: true, duration: 0.2)
            NSAnimationContext.runAnimationGroup({ $0.duration = 0.2 * self.pace; panel?.animator().alphaValue = 0 }) {
                MainActor.assumeIsolated { self.finishClosing() }
            }
        }
    }

    private func finishClosing() {
        guard !isOpen else { return }
        // The tools grow out of the notch just as the panel is back in it, with no gap.
        if presentsNext {
            presentsNext = false
            startPresenting()
        }
        light?.hide()
        panel?.orderOut(nil)
        if let next = recordsNext {
            recordsNext = nil
            startRecording(next.source, next.quality, next.sound)
        }
        fadeShape(to: 1, duration: 0)
        if let selectedTab { contents[selectedTab]?.didHide() }
        stopKeyMonitor()
        updatePill()
        refreshMarks()
        if needsRebuild {
            needsRebuild = false
            discardPanel()
        }
        showQuestion()
    }

    // MARK: Zoom's start

    /// Zoom's start and end: the notch, or a small half circle hanging from the top
    /// edge, centred on the notch.
    private var seedShape: NSRect {
        settings.zoomStart == .dot ? dotShape : notchShape
    }

    private var dotShape: NSRect { NotchOutline.dot(midX: notchShape.midX, top: canvas.height) }

    private var seedRadius: CGFloat { settings.zoomStart == .dot ? seedShape.height : notchRadius }

    /// Fades the island's shape (its colour) to `opacity`; at once when `duration` is 0.
    private func fadeShape(to opacity: Float, duration: CFTimeInterval,
                           completion: (@MainActor () -> Void)? = nil) {
        guard let shape else { completion?(); return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        CATransaction.setCompletionBlock { MainActor.assumeIsolated { completion?() } }
        if duration > 0 {
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = shape.presentation()?.opacity ?? shape.opacity
            fade.toValue = opacity
            fade.duration = duration * pace
            fade.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            shape.add(fade, forKey: "fade")
        } else {
            shape.removeAnimation(forKey: "fade")
        }
        shape.opacity = opacity
        CATransaction.commit()
    }

    /// The end of closing, once the shape is back in the notch. With the light on it fades
    /// in `duration`, and the light goes back in round the notch. With the light off it
    /// draws in to a small half circle at the middle, which fades; a timer's pill takes
    /// its place just as it is.
    private func fadeAway(_ duration: CFTimeInterval, then next: @escaping @MainActor () -> Void) {
        if actions.live != nil, cameraLeft != nil {
            next()
        } else if settings.lightEnabled, !reduceMotion {
            fadeShape(to: 0, duration: duration, completion: next)
        } else if actions.live != nil {
            next()
        } else {
            let fade: @MainActor () -> Void = { [weak self] in
                guard let self, !self.isOpen else { return }
                self.fadeShape(to: 0, duration: 0.2, completion: next)
            }
            // Zoom from the half circle has already gone back to it.
            if animation == .zoom, settings.zoomStart == .dot { fade(); return }
            morph(to: dotShape, radius: dotShape.height, duration: 0.2, spring: false, completion: fade)
        }
    }

    private func setContent(alpha: CGFloat, duration: TimeInterval) {
        guard duration > 0 else {
            body?.alphaValue = alpha
            return
        }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = duration * pace
            body?.animator().alphaValue = alpha
        }
    }

    /// How long the shape's spring takes to come to rest, at a pace of 1.
    private static let springSettles: TimeInterval = NotchOutline.spring(pace: 1).settlingDuration

    private func after(_ seconds: TimeInterval, _ work: @escaping @MainActor () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds * pace) {
            MainActor.assumeIsolated { work() }
        }
    }

    // MARK: Windows

    /// Transparent windows over the notch: they open the island on hover and toggle it
    /// on click. They sit above the island, so clicking the notch also closes it. One per
    /// screen the island can open on; on a screen without a notch it stands in the middle
    /// of the menu bar, unless that is left to the hotkey alone.
    private func installHitWindow() {
        guard settings.isEnabled else {
            // Switched off: the notch does nothing at all.
            removeHitWindows()
            return
        }
        // Taking clicks can't be undone on a window, so a change of trigger replaces them.
        if hitTakesClicks != takesClicks { removeHitWindows() }
        hitTakesClicks = takesClicks
        if let screen = activeScreen { notch = NotchGeometry.frame(for: settings, on: screen) }

        let screens = targetScreens.filter {
            NotchGeometry.detectedSize(on: $0) != nil || settings.noNotch != .hotkeyOnly
        }
        let ids = Set(screens.map(\.displayID))
        for (id, hit) in hits where !ids.contains(id) {
            hit.window.orderOut(nil)
            hits[id] = nil
        }
        for screen in screens {
            let rect = closedRect(on: screen)
            if let hit = hits[screen.displayID] {
                hit.window.setFrame(rect, display: true)
                hit.view.frame = NSRect(origin: .zero, size: rect.size)
            } else {
                hits[screen.displayID] = makeHitWindow(rect)
            }
        }
        refreshMarks()
    }

    private func makeHitWindow(_ rect: NSRect) -> (window: NSPanel, view: NotchHoverView) {
        let hit = NSPanel(contentRect: rect, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        hit.level = NSWindow.Level(NSWindow.Level.statusBar.rawValue + 1)
        hit.animationBehavior = .none
        hit.backgroundColor = .clear
        hit.isOpaque = false
        hit.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary]
        // A window with nothing drawn lets clicks through to what is below it (pointer
        // tracking still works). Only the click trigger needs the clicks; otherwise they
        // keep reaching the menu bar and nothing changes focus.
        if takesClicks { hit.ignoresMouseEvents = false }
        let view = NotchHoverView(frame: NSRect(origin: .zero, size: rect.size))
        configure(view)
        view.onHover = { [weak self] in
            // The click that unlocks the keyboard or stops a recording goes to the closed notch.
            guard let self, self.actions.keyboardLockedUntil == nil, !self.actions.recorder.isOn else { return }
            self.open()
        }
        view.onHint = { [weak self] in self?.showHint() }
        view.onHintEnd = { [weak self] in self?.endHint() }
        view.onLeave = { [weak self] in self?.pointerLeftWhileOpening() }
        view.onFileDrag = { [weak self] in self?.openShelf() }
        view.onFileDrop = { [weak self] urls in
            self?.openShelf()
            (self?.contents[.shelf] as? ShelfContent)?.add(urls)
        }
        view.target = self
        view.action = #selector(notchClicked)
        hit.contentView = view
        hit.orderFrontRegardless()
        return (hit, view)
    }

    private func removeHitWindows() {
        hits.values.forEach { $0.window.orderOut(nil) }
        hits = [:]
    }

    /// The closed island's area on `screen`: its notch, with the live pill's wings on the
    /// screen that shows the pill.
    private func closedRect(on screen: NSScreen) -> NSRect {
        let rect = screen.displayID == activeScreen?.displayID ? closedRect : NotchGeometry.frame(for: settings, on: screen)
        // Room for the drawn notch's curved top corners.
        return isPlacing ? rect.insetBy(dx: -ear, dy: 0) : rect
    }

    /// The thin mark on screens without a notch, and the notch itself while it is moved.
    /// Hidden while the island shows there.
    private func refreshMarks() {
        let active = activeScreen?.displayID
        for (id, hit) in hits {
            let screen = NSScreen.screens.first { $0.displayID == id }
            let noNotch = screen.map { NotchGeometry.detectedSize(on: $0) == nil } ?? false
            let covered = id == active && (isOpen || hinting || pill?.isShowing == true)
            hit.view.showsMark = settings.noNotch == .mark && noNotch && !covered
            // At the camera, or marked already, there is nothing to draw.
            let isMoved = screen.map { NotchGeometry.cameraLeft(by: NotchGeometry.frame(for: settings, on: $0), on: $0) != nil } ?? false
            hit.view.notch = isPlacing && isMoved && !covered ? .init(color: settings.color.nsColor, radius: notchRadius, ear: ear) : nil
            // Near the screen's edge the open island has tabs where the notch was: they get
            // the clicks.
            if id == active, isOpen, takesClicks, abs(notch.midX - middle) >= 1 {
                hit.window.orderOut(nil)
            } else if !hit.window.isVisible {
                hit.window.orderFrontRegardless()
            }
        }
    }

    /// Shows the notch where it goes, for as long as it is moved and a moment more. Otherwise
    /// it is as invisible there as it is behind the camera.
    private func showPlace() {
        placing?.cancel()
        isPlacing = true
        hits.values.forEach { $0.view.alphaValue = 1 }
        let work = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.hidePlace() } }
        placing = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2, execute: work)
    }

    private func hidePlace() {
        isPlacing = false
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.3
            hits.values.forEach { $0.view.animator().alphaValue = 0 }
        }, completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                guard let self, !self.isPlacing else { return }
                self.installHitWindow()
                self.hits.values.forEach { $0.view.alphaValue = 1 }
            }
        })
    }

    /// The island on screen, open.
    private var islandScreenRect: NSRect? {
        panel.map { fullShape.offsetBy(dx: $0.frame.minX + margin, dy: $0.frame.minY + margin) }
    }

    /// The island's shape as it is on screen right now, mid-animation included.
    private var currentShapeScreenRect: NSRect? {
        guard let panel, let shape, let box = (shape.presentation()?.path ?? shape.path)?.boundingBox else { return nil }
        return box.offsetBy(dx: panel.frame.minX + margin, dy: panel.frame.minY + margin)
    }

    /// Opened by resting the pointer and still growing: the pointer left the notch. Unless
    /// it went into the part of the island already shown, the island closes at once,
    /// going back from where it is. Inside it, the island stays, and closes after all if
    /// the pointer is gone when it lands.
    private func pointerLeftWhileOpening() {
        // A recording on its way to the shelf opened it, not the pointer.
        guard settings.trigger == .hover, isOpen, isOpening, flight == nil else { return }
        let mouse = NSEvent.mouseLocation
        // Going down into the island already shown keeps it; anywhere else (along the
        // menu bar, off the side) closes it.
        if let shown = currentShapeScreenRect, NSMouseInRect(mouse, shown, false), mouse.y < notch.minY {
            leftWhileOpening = true
        } else {
            close()
        }
    }

    /// The opening has landed: if the pointer left on the way and is not over the
    /// island now, it closes.
    private func openingSettled(_ id: Int) {
        guard id == openingID, isOpen else { return }
        isOpening = false
        guard leftWhileOpening else { return }
        leftWhileOpening = false
        let mouse = NSEvent.mouseLocation
        if let island = islandScreenRect, !NSMouseInRect(mouse, island, false) { close() }
    }

    private func discardPanel() {
        contents.values.forEach { $0.view.removeFromSuperview() }
        panel?.orderOut(nil)
        panel?.delegate = nil
        panel = nil
        shape = nil
        light = nil
        body = nil
        band = nil
        contentHost = nil
        pill?.orderOut(nil)
        pill = nil
        updatePill()
    }

    // From the top: the notch with the tab icons beside the camera, then the tab.
    private let gap = NotchGeometry.panelGap
    private let bottomPadding = NotchGeometry.panelBottom

    private func makePanel(on screen: NSScreen) -> IslandPanel {
        let tabs = settings.visibleTabs
        normalSize = NotchGeometry.panelSize(for: settings, notch: notch.size, screen: screen.frame.size)
        let width = normalSize.width, height = normalSize.height
        islandSize = normalSize
        // Room on each side for the curved top corners.
        canvas = NSSize(width: width + 2 * IslandLight.ear, height: max(height, recorderSize.height))

        let windowSize = NSSize(width: canvas.width + 2 * margin, height: canvas.height + margin)
        let open = NSRect(x: notch.midX - width / 2, y: 0, width: width, height: height)
        middle = open.moved(into: NotchGeometry.room(beside: notch, on: screen.frame)).midX
        let origin = NSPoint(x: middle - windowSize.width / 2, y: screen.frame.maxY - windowSize.height)
        let panel = IslandPanel(
            contentRect: NSRect(origin: origin, size: windowSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: false
        )
        panel.level = .statusBar
        // No system appear animation: it moves the window up into place as it shows.
        panel.animationBehavior = .none
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isReleasedWhenClosed = false
        panel.appearance = NSAppearance(named: .darkAqua)
        panel.delegate = self

        let root = NSView(frame: NSRect(origin: .zero, size: windowSize))
        root.wantsLayer = true

        // The island: a coloured view clipped by the animated shape.
        // As big as the window, so the shape can spring past its size without being cut
        // square at the edges; its coordinates still start where the island's room does.
        let island = NSView(frame: root.bounds)
        island.setBoundsOrigin(NSPoint(x: -margin, y: -margin))
        island.wantsLayer = true
        island.layer?.backgroundColor = settings.color.nsColor.cgColor
        let shape = CAShapeLayer()
        shape.path = path(notchShape, radius: notchRadius)
        island.layer?.mask = shape
        self.shape = shape

        // Everything inside fades in once the shape has landed.
        let body = NSView(frame: fullShape)
        body.identifier = IslandUI.islandBodyID
        island.addSubview(body)
        self.body = body

        let band = TabIconBand(frame: NSRect(x: 0, y: islandSize.height - notch.height, width: islandSize.width, height: notch.height),
                               left: settings.kinds(in: .left), right: settings.kinds(in: .right),
                               camera: cameraLeft?.offsetBy(dx: islandSize.width / 2 - middle, dy: 0))
        band.onSelect = { [weak self] in self?.pick($0) }
        band.autoresizingMask = [.width, .minYMargin]
        body.addSubview(band)
        self.band = band

        if tabs.isEmpty {
            selectedTab = nil
            let note = IslandUI.label(L10n.Island.noTabs, size: 12, color: IslandUI.secondary)
            note.translatesAutoresizingMaskIntoConstraints = true
            note.alignment = .center
            note.frame = NSRect(x: 0, y: bottomPadding, width: islandSize.width, height: 20)
            body.addSubview(note)
        } else {
            let host = NSView(frame: NSRect(x: 16, y: bottomPadding, width: islandSize.width - 32,
                                            height: islandSize.height - notch.height - gap - bottomPadding))
            host.autoresizingMask = [.width, .height]
            body.addSubview(host)
            contentHost = host
        }
        root.addSubview(island)

        // The light sits above the island, unclipped.
        let light = IslandLight(settings: settings, frame: NSRect(origin: NSPoint(x: margin, y: margin), size: canvas))
        root.layer?.addSublayer(light.layer)
        self.light = light

        panel.contentView = root
        return panel
    }

    // MARK: Island size

    /// The Features tab's size: the window's width, and the height its rows of buttons
    /// need (one row at least).
    private var featuresSize: NSSize {
        let rows = FeaturesView.height(for: settings.featureKinds.count, columns: settings.featuresColumns)
        return NSSize(width: normalSize.width, height: notch.height + gap + rows + bottomPadding)
    }

    /// With the recorder open in it: its choices need more than one row of buttons.
    private var recorderSize: NSSize {
        NSSize(width: featuresSize.width,
               height: max(featuresSize.height, notch.height + gap + ActionControls.recorderHeight + bottomPadding))
    }

    private func size(for kind: IslandTabKind) -> NSSize {
        guard kind == .features else { return normalSize }
        // A tab opened inside Features gets the whole island.
        let open = (contents[.features] as? FeaturesContent)?.openKind
        if let open, !open.isAction { return normalSize }
        return open == .recorder ? recorderSize : featuresSize
    }

    /// Gives the island the size the tab needs; animated while it shows. Only the shape
    /// moves: what is inside keeps its place under the top edge. Growing, the room is
    /// there at once and the shape uncovers it; shrinking, the room goes once the shape
    /// has closed over it. `completion` runs as soon as the room is in place.
    private func fitIsland(to size: NSSize, animated: Bool, completion: (@MainActor () -> Void)? = nil) {
        guard size != islandSize, let body else { completion?(); return }
        let growing = size.height >= islandSize.height
        islandSize = size
        guard animated else {
            body.frame = fullShape
            completion?()
            return
        }
        if growing { body.frame = fullShape }
        completion?()
        morph(to: fullShape, radius: openRadius, duration: 0.3, spring: false)
        guard !growing else { return }
        // Wait for the circle inside Features to finish shrinking too, so nothing shifts
        // under it.
        let settle = max(0.3 * pace, 0.5)
        DispatchQueue.main.asyncAfter(deadline: .now() + settle) { [weak self] in
            guard let self, self.islandSize == size else { return }
            self.body?.frame = self.fullShape
        }
    }

    // MARK: Tabs

    private func content(for kind: IslandTabKind) -> IslandContent {
        if let existing = contents[kind] { return existing }
        let made: IslandContent
        switch kind {
        case .terminal:
            let terminal = TerminalContent(settings: settings)
            terminal.onExit = { [weak self] in self?.close() }
            made = terminal
        case .features:
            let features = FeaturesContent(actions: actions, kinds: settings.featureKinds, columns: settings.featuresColumns,
                                           background: settings.color.nsColor) {
                [weak self] kind in self?.content(for: kind) ?? NoteContent()
            }
            features.onPanel = { [weak self] _, done in
                guard let self, self.isOpen, self.selectedTab == .features else { done(); return }
                self.fitIsland(to: self.size(for: .features), animated: true, completion: done)
            }
            made = features
        case .keepAwake, .timer, .stopwatch, .clock, .present, .keyboardLock, .recorder:
            made = ActionContent(kind: kind, actions: actions)
        case .shelf:
            let shelf = ShelfContent()
            shelf.mode = settings.shelfMode
            shelf.onAdd = { [weak self] in self?.noteActivity(in: .shelf) }
            made = shelf
        case .note:
            let note = NoteContent()
            note.onEdit = { [weak self] in self?.noteActivity(in: .note) }
            made = note
        case .clipboard: made = ClipboardContent(watcher: clipboard)
        case .snippets:
            let snippets = SnippetsContent()
            snippets.onAdd = { [weak self] in self?.noteActivity(in: .snippets) }
            made = snippets
        case .screenshots: made = ScreenshotsContent()
        case .agenda: made = AgendaContent()
        case .reminders: made = RemindersContent()
        case .nowPlaying: made = NowPlayingContent()
        case .mirror:
            let mirror = MirrorContent()
            mirror.camera = settings.mirrorCamera
            made = mirror
        }
        contents[kind] = made
        return made
    }

    /// The tab to open on: one with something new, else the one picked last, else the
    /// home tab (the terminal or Features), else the first one.
    private var openingTab: IslandTabKind? {
        let tabs = settings.visibleTabs
        if let pendingTab, tabs.contains(pendingTab) { return pendingTab }
        let last = UserDefaults.standard.string(forKey: Self.lastTabKey).flatMap(IslandTabKind.init(rawValue:))
        if let last, tabs.contains(last) { return last }
        let home = UserDefaults.standard.string(forKey: Self.homeTabKey).flatMap(IslandTabKind.init(rawValue:))
        if let home, tabs.contains(home) { return home }
        return tabs.first { $0.isHome } ?? tabs.first
    }

    /// The user picked a tab: what was new elsewhere counts as seen.
    private func pick(_ kind: IslandTabKind) {
        if kind != pendingTab { pendingTab = nil }
        if Self.rememberedTabs.contains(kind) { UserDefaults.standard.set(kind.rawValue, forKey: Self.lastTabKey) }
        if kind.isHome { UserDefaults.standard.set(kind.rawValue, forKey: Self.homeTabKey) }
        show(kind)
    }

    /// The tab that holds a feature: its own, or Features when it sits inside.
    private func holder(of kind: IslandTabKind) -> IslandTabKind? {
        if settings.visibleTabs.contains(kind) { return kind }
        return settings.featureKinds.contains(kind) ? .features : nil
    }

    /// Something new in a feature, such as a dropped file or a timer that ran out.
    private func noteActivity(in feature: IslandTabKind) {
        guard let kind = holder(of: feature) else { return }
        // Already looking at it: nothing to point at.
        if isOpen, selectedTab == kind { pendingTab = kind; return }
        pendingTab = kind
        band?.mark(kind)
    }

    /// Puts a tab's view in the island, at the size it needs, and gives it the keyboard.
    private func show(_ kind: IslandTabKind, animated: Bool = true) {
        guard let contentHost else { return }
        // The new tab first: a feature open inside Features closes as Features hides, and
        // must not size the island for Features on its way out.
        let previous = selectedTab
        selectedTab = kind
        if let previous, previous != kind { contents[previous]?.didHide() }
        fitIsland(to: size(for: kind), animated: animated)
        contentHost.subviews.forEach { $0.removeFromSuperview() }
        let content = self.content(for: kind)
        content.view.frame = contentHost.bounds
        content.view.autoresizingMask = [.width, .height]
        content.view.translatesAutoresizingMaskIntoConstraints = true
        contentHost.addSubview(content.view)
        content.willShow()
        selectedTab = kind
        band?.select(kind)
        band?.mark(pendingTab == kind ? nil : pendingTab)
        panel?.makeFirstResponder(content.firstResponder ?? panel?.contentView)
    }

    /// Files dragged onto the notch: open on the shelf, in its tab or inside Features.
    private func openShelf() {
        guard let tab = holder(of: .shelf) else { return }
        pendingTab = tab
        if !isOpen { open() }
        if selectedTab != tab { show(tab) }
        if tab == .features { (contents[.features] as? FeaturesContent)?.open(.shelf) }
    }

    /// ⌘1 to ⌘9 pick a tab, in the order of the icons, while the island is open.
    private func startKeyMonitor() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
                  let digit = event.charactersIgnoringModifiers.flatMap(Int.init), (1...9).contains(digit) else { return event }
            let order = self.band?.order ?? []
            guard digit <= order.count else { return event }
            self.pick(order[digit - 1])
            return nil
        }
    }

    private func stopKeyMonitor() {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
    }

    // MARK: Hint and live pill

    /// With the click trigger: the light runs along the notch and stays lit while the
    /// pointer is on it; nothing opens.
    private func showHint() {
        guard !isOpen, !reduceMotion else { return }
        followPointer()
        guard let screen = activeScreen else { return }
        if hinting {
            // Back on the notch while the light was going out: light it again.
            guard hintEnding else { return }
            hintEnding = false
            light?.intro(on: notchShape, radius: notchRadius) { [weak self] in self?.holdHint() }
            return
        }
        let panel = self.panel ?? makePanel(on: screen)
        self.panel = panel
        hinting = true
        hintEnding = false
        refreshMarks()
        shape?.path = path(notchShape, radius: notchRadius)
        // Clear at first: the light runs round the notch, then the colour fades in.
        fadeShape(to: 0, duration: 0)
        setContent(alpha: 0, duration: 0)
        panel.contentView?.layer?.sublayerTransform = CATransform3DIdentity
        panel.alphaValue = 1
        light?.hide()
        panel.orderFrontRegardless()
        // The live pill stays above the hint's black shape, so its time keeps showing;
        // the light runs just outside it.
        if pill?.isShowing == true { pill?.orderFrontRegardless() }
        light?.intro(on: notchShape, radius: notchRadius) { [weak self] in self?.holdHint() }
    }

    /// The intro has run: keep the whole edge lit until the pointer leaves.
    private func holdHint() {
        guard hinting, !hintEnding, !isOpen else { return }
        light?.lightWholeEdge()
        fadeShape(to: 1, duration: 0.25)
    }

    /// The pointer left the notch: the light goes out the way it came.
    private func endHint() {
        guard hinting, !hintEnding, !isOpen else { return }
        hintEnding = true
        // The colour fades out first, then the light goes back in.
        fadeShape(to: 0, duration: 0.2) { [weak self] in
            guard let self, self.hinting, self.hintEnding, !self.isOpen else { return }
            self.light?.intro(on: self.notchShape, radius: self.notchRadius, reverse: true) { [weak self] in
                guard let self, self.hinting, self.hintEnding, !self.isOpen else { return }
                self.hinting = false
                self.hintEnding = false
                self.light?.hide()
                self.panel?.orderOut(nil)
                self.fadeShape(to: 1, duration: 0)
                self.refreshMarks()
            }
        }
    }

    private func actionsChanged() {
        (contents[.features] as? FeaturesContent)?.refresh()
        for kind in [IslandTabKind.keepAwake, .timer, .stopwatch, .clock, .keyboardLock, .recorder] {
            (contents[kind] as? ActionContent)?.refresh()
        }
        // The pill came or went: the closed shape, and the area that takes the pointer, change.
        let showsLive = actions.live != nil
        if showsLive != showedLive {
            showedLive = showsLive
            installHitWindow()
        }
        updatePill()
    }

    private func lidChanged() {
        actionsChanged()
        // Back from the password dialog.
        if isOpen, actions.lid.state != .asking { panel?.makeKey() }
    }

    /// The timer, the stopwatch or a keep awake about to end, beside the notch while the
    /// island is closed.
    private func updatePill() {
        // A pill alert takes the live pill's spot; a card leaves it beside the camera.
        guard banner?.isShowing != true || banner?.isCard == true else { return }
        guard settings.isEnabled, !isOpen, !presenter.isActive, let live = actions.live, activeScreen != nil else {
            pill?.leave()
            refreshMarks()
            return
        }
        let pill = self.pill ?? LivePill(frame: closedRect, color: settings.color.nsColor, radius: notchRadius)
        pill.onClick = { [weak self] in self?.notchClicked() }
        self.pill = pill
        pill.show(live, awakeEnding: actions.keepAwakeEnding)
        refreshMarks()
    }

    // MARK: Alerts

    /// Watches only while the island and at least one alert are on.
    private func updateAlerts() {
        guard settings.isEnabled, settings.alerts.anyOn else {
            alertMonitor = nil
            dropBanner()
            return
        }
        if let alertMonitor {
            alertMonitor.update(settings.alerts)
        } else {
            let monitor = AlertMonitor(settings: settings.alerts)
            monitor.onAlert = { [weak self] alert in self?.showAlert(alert) }
            alertMonitor = monitor
        }
    }

    /// A sample of one kind of alert, from the dashboard, to see how it looks.
    func previewAlert(_ kind: String) {
        guard let kind = NotchAlertKind(rawValue: kind) else { return }
        if kind == .timer {
            showTimerAlert(length: 300)
        } else {
            showAlert(AlertMonitor.sample(kind))
        }
    }

    /// The sound played again while the timer's alert waits to be dismissed.
    private var chime: Timer?

    private func timerFinished() {
        guard settings.alerts.timer, settings.isEnabled, !isOpen, !presenter.isActive else { return }
        actions.holdsFinish = true
        showTimerAlert(length: actions.timerLength)
    }

    /// Keep awake ran out while the timer's alert was up: its alert comes after that one.
    private var awakeAlertWaits = false

    private func keepAwakeFinished() {
        guard settings.alerts.keepAwake, settings.isEnabled, !isOpen, !presenter.isActive else { return }
        if actions.holdsFinish, banner?.isShowing == true {
            awakeAlertWaits = true
            return
        }
        NSSound(named: "Glass")?.play()
        showAlert(AlertMonitor.keepAwakeEnded(length: actions.keepAwakeLength))
    }

    private var linkLimit = AlertLimit()
    /// Came while an alert waited to be dismissed: shows after that one.
    private var nextAlert: NotchAlert?

    /// Another app or a script opened a `gubox://alert` link.
    func showAlert(link: String, sender: pid_t?) {
        guard settings.alerts.otherApps, let link = AlertLink(link), linkLimit.allows() else { return }
        showInTurn(link.alert(sender: sender))
    }

    /// The dashboard saw a connection to a reported server.
    func showSuspicious(_ text: String) {
        let parts = text.split(separator: "\n", maxSplits: 1).map(String.init)
        guard parts.count == 2 else { return }
        showInTurn(.suspicious(app: parts[0], server: parts[1]))
    }

    /// Files didn't reach the phone. No answer when it can't show: the Android helper then does.
    func showUnsent(_ text: String) {
        let parts = text.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 2, canShowAlert else { return }
        showInTurn(.unsent(parts[0], folder: parts[1].isEmpty ? nil : URL(fileURLWithPath: parts[1], isDirectory: true)))
        GuBoxMessage.androidUnsentShown.post(to: GuBoxProcess.androidID)
    }

    /// Files or text that came from the phone's guBOX app.
    func showArrived(_ text: String) {
        let parts = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 3, canShowAlert else { return }
        showInTurn(.arrived(parts[0], from: parts[1], file: parts[2].isEmpty ? nil : URL(fileURLWithPath: parts[2])))
    }

    private func showInTurn(_ alert: NotchAlert) {
        if banner?.isWaiting == true { nextAlert = alert } else { showAlert(alert) }
    }

    // MARK: Agents

    /// Alerts, questions, files and keep awake, for Claude and other agents.
    private let agentDesk = AgentDesk()
    /// The alert last shown.
    private var shownAlert: UUID?

    private func startAgentDesk() {
        agentDesk.obstacle = { [weak self] in
            guard let self, self.settings.isEnabled, self.activeScreen != nil else { return "the Notch is switched off." }
            return self.isOpen ? "the user has the Notch open." : self.presenter.isActive ? "the user is presenting." : nil
        }
        agentDesk.onAlert = { [weak self] in self?.showInTurn($0) }
        agentDesk.onQuestions = { [weak self] in self?.questionsChanged() }
        agentDesk.addToShelf = { [weak self] files in
            guard let self, self.settings.isActive(.shelf), let shelf = self.content(for: .shelf) as? ShelfContent else { return false }
            shelf.add(files, moves: false)
            return true
        }
        agentDesk.keepAwake = { [weak self] in self?.actions.keepAwake(minutes: $0, agent: $1) ?? .failed("The Notch is closing.") }
        agentDesk.update()
    }

    /// The user changed what agents may use.
    func updateAgents() { agentDesk.update() }

    private func questionsChanged() {
        // The agent stopped waiting for the one that shows.
        if let banner, banner.isQuestion, banner.isShowing, !agentDesk.questions.contains(where: { $0.alert.id == shownAlert }) {
            banner.hide()
        } else {
            showQuestion()
        }
    }

    /// The first question that waits, once nothing else shows. One that another alert or the
    /// panel took the place of comes back this way.
    private func showQuestion() {
        guard let question = agentDesk.questions.first, banner?.isShowing != true else { return }
        showAlert(question.alert)
    }

    private func press(_ button: NotchAlert.Button) {
        switch button.action {
        case .page(let url): NSWorkspace.shared.open(url)
        case .folder(let url): NSWorkspace.shared.activateFileViewerSelecting([url])
        case .app(let url): GuBoxProcess.launch(url, activates: true)
        case .suspicious:
            // The dashboard is open as long as it records.
            if GuBoxProcess.isRunning(GuBoxProcess.dashboardID) {
                GuBoxMessage.showDashboard.post(section: GuBoxMessage.suspiciousSection)
            }
        }
    }

    private func alertHidden() {
        updatePill()
        defer { showQuestion() }
        guard awakeAlertWaits else {
            if let next = nextAlert {
                nextAlert = nil
                showAlert(next)
            }
            return
        }
        awakeAlertWaits = false
        // Turned on again meanwhile, or the panel is open: old news.
        if !actions.keepsAwake { keepAwakeFinished() }
    }

    private func showTimerAlert(length: Int) {
        guard settings.isEnabled, !isOpen, !presenter.isActive else { return }
        let alert = NotchAlert(symbol: "timer", title: L10n.Alerts.timerDone, value: TimeChoice.label(seconds: length),
                               detail: L10n.Alerts.timesUp, tone: .warning, short: L10n.Alerts.timerDone,
                               sticky: true, dismissible: true)
        showAlert(alert)
        chime?.invalidate()
        guard settings.alerts.timerRepeat else { return }
        chimeRings = 0
        let timer = Timer(timeInterval: 4, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.ring() }
        }
        RunLoop.main.add(timer, forMode: .common)
        chime = timer
    }

    /// Rings again while the alert shows, for up to a minute.
    private var chimeRings = 0

    private func ring() {
        chimeRings += 1
        guard banner?.isShowing == true, chimeRings <= 15 else {
            stopChime()
            return
        }
        NSSound(named: "Glass")?.play()
    }

    private func stopChime() {
        chime?.invalidate()
        chime = nil
    }

    private func dropBanner() {
        awakeAlertWaits = false
        banner?.orderOut(nil)
        banner = nil
        // Once the change that took it away is done.
        if !agentDesk.questions.isEmpty { DispatchQueue.main.async { [weak self] in self?.showQuestion() } }
    }

    /// Alerts are left out while the island is open (it is in the way, and the user is
    /// there) and while presenting.
    private var canShowAlert: Bool { settings.isEnabled && !isOpen && !presenter.isActive && activeScreen != nil }

    private func showAlert(_ alert: NotchAlert) {
        guard canShowAlert else { return }
        let banner = self.banner ?? AlertBanner(
            notch: notch, room: roomBesideNotch, style: settings.alerts.style, color: settings.color.nsColor,
            radius: notchRadius, ear: ear, lightEdge: settings.alerts.lightEdge)
        // Another alert in its place, or the panel opening, lets "0:00" go as usual.
        if alert.symbol != "timer" { actions.holdsFinish = false }
        banner.onClick = { [weak self] in
            self?.stopChime()
            self?.actions.holdsFinish = false
            self?.open()
        }
        banner.onDismiss = { [weak self] in
            self?.stopChime()
            // The timer's alert takes "0:00" with it.
            if alert.symbol == "timer" { self?.actions.clearFinishedTimer() }
            self?.agentDesk.answer(alert.id, choice: nil)
        }
        banner.onChoice = { [weak self] in self?.agentDesk.answer(alert.id, choice: $0) }
        shownAlert = alert.id
        banner.onButton = { [weak self] in if let button = alert.button { self?.press(button) } }
        self.banner = banner
        banner.show(alert, seconds: settings.alerts.seconds)
        if !banner.isCard {
            // The live pill sits on the same spot; it comes back when the alert has gone.
            pill?.orderOut(nil)
        } else {
            // The card hangs below; the timer stays beside the camera, above the card.
            updatePill()
            if pill?.isShowing == true { pill?.orderFrontRegardless() }
        }
        banner.onHidden = { [weak self] in self?.alertHidden() }
    }

    // MARK: The dashboard in the Trash

    /// Also with the panel switched off: the question matters more than the setting.
    private func startRemovalNotice() {
        removal.place = { [weak self] in
            guard let self, let screen = self.activeScreen else { return nil }
            let notch = NotchGeometry.frame(for: self.settings, on: screen)
            return .init(notch: notch, room: NotchGeometry.room(beside: notch, on: screen.frame), color: self.settings.color.nsColor,
                         radius: self.notchRadius, ear: self.ear, tallest: self.settings.windowHeight)
        }
        removal.onShow = { [weak self] in
            self?.close(restoreFocus: false)
            self?.dropBanner()
            self?.pill?.orderOut(nil)
        }
        removal.onHidden = { [weak self] in self?.updatePill() }
        removal.start()
    }

    // MARK: NSWindowDelegate

    nonisolated func windowDidResignKey(_ notification: Notification) {
        MainActor.assumeIsolated {
            // The password dialog for the lid takes the focus only for a moment.
            if isOpen, settings.closeOnFocusLoss, actions.lid.state != .asking { close(restoreFocus: false) }
        }
    }
}

/// A borderless panel that can take keyboard focus.
final class IslandPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    /// This helper has no menu bar, where macOS looks these keys up, so the panel does it.
    private static let editKeys: [String: Selector] = [
        "c": #selector(NSText.copy(_:)),
        "v": #selector(NSText.paste(_:)),
        "x": #selector(NSText.cut(_:)),
        "a": #selector(NSText.selectAll(_:))
    ]

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if super.performKeyEquivalent(with: event) { return true }
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting(.capsLock)
        guard modifiers == .command,
              let action = event.charactersIgnoringModifiers.flatMap({ Self.editKeys[$0.lowercased()] }),
              let responder = firstResponder, responder.responds(to: action) else { return false }
        // Without a selection, copying in the terminal would empty the clipboard.
        let item = NSMenuItem(title: "", action: action, keyEquivalent: "")
        if (responder as? NSUserInterfaceValidations)?.validateUserInterfaceItem(item) != false {
            responder.tryToPerform(action, with: self)
        }
        return true
    }
}

/// The notch area: toggles the island on click, opens it (or shows the hint) when the
/// pointer rests on it, and takes files dragged onto it for the shelf.
@MainActor
final class NotchHoverView: NSButton {
    var onHover: (() -> Void)?
    var onHint: (() -> Void)?
    /// The pointer left the notch after a hint.
    var onHintEnd: (() -> Void)?
    /// The pointer left the notch with the hover trigger.
    var onLeave: (() -> Void)?
    var onFileDrag: (() -> Void)?
    var onFileDrop: (([URL]) -> Void)?
    var delay: TimeInterval = 0.15
    var opensOnHover = false
    var hints = true
    /// A thin bar in the middle of the menu bar, where a screen has no notch.
    var showsMark = false {
        didSet { if showsMark != oldValue { needsDisplay = true } }
    }
    var acceptsFiles = true {
        didSet { registerForDraggedTypes(acceptsFiles ? [.fileURL] : []) }
    }
    private var pending: DispatchWorkItem?

    /// The closed notch's look, with room on both sides for its curved corners.
    struct Notch: Equatable {
        let color: NSColor
        let radius: CGFloat
        let ear: CGFloat
    }

    /// The notch itself, while it is moved.
    var notch: Notch? {
        didSet { if notch != oldValue { needsDisplay = true } }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        isBordered = false
        title = ""
        registerForDraggedTypes([.fileURL])
    }

    required init?(coder: NSCoder) { nil }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        if let notch {
            let path = NSBezierPath(cgPath: NotchOutline.path(bounds.insetBy(dx: notch.ear, dy: 0), radius: notch.radius, ear: notch.ear))
            // A button counts from its top edge, the outline from its bottom.
            if isFlipped { path.transform(using: AffineTransform(m11: 1, m12: 0, m21: 0, m22: -1, tX: 0, tY: bounds.height)) }
            notch.color.setFill()
            path.fill()
        }
        guard showsMark else { return }
        let width = min(64, bounds.width * 0.35)
        let bar = NSRect(x: bounds.midX - width / 2, y: bounds.maxY - 7, width: width, height: 4)
        NSColor.secondaryLabelColor.withAlphaComponent(0.45).setFill()
        NSBezierPath(roundedRect: bar, xRadius: 2, yRadius: 2).fill()
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways], owner: self))
    }

    // The wait means passing over the notch on the way to the menu bar does nothing.
    // guBOX Notch is never the active app when the notch is clicked; without this,
    // macOS takes the first click for activating the window and the island never opens.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// Acts on press, not release, and skips NSButton's tracking loop.
    override func mouseDown(with event: NSEvent) {
        pending?.cancel()
        pending = nil
        sendAction(action, to: target)
    }

    override func mouseEntered(with event: NSEvent) {
        guard opensOnHover || hints else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.opensOnHover ? self.onHover?() : self.onHint?()
        }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    override func mouseExited(with event: NSEvent) {
        pending?.cancel()
        pending = nil
        if hints, !opensOnHover { onHintEnd?() }
        if opensOnHover { onLeave?() }
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard acceptsFiles else { return [] }
        onFileDrag?()
        return .copy
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let urls = sender.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        guard !urls.isEmpty else { return false }
        onFileDrop?(urls)
        return true
    }
}

/// The notch widened to each side while the island is closed: a symbol on the left of the
/// camera, the time on the right. A click opens the island.
@MainActor
final class LivePill: NSPanel {
    var onClick: (() -> Void)?
    /// From when it shows until it starts to leave.
    private(set) var isShowing = false
    private let icon = NSImageView()
    /// Keep awake is about to end: its icon, blinking.
    private let cup = NSImageView()
    private let text = NSTextField(labelWithString: "")
    static let wing: CGFloat = 74

    /// `frame`: the notch with a wing on each side.
    init(frame: NSRect, color: NSColor, radius: CGFloat) {
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = .statusBar
        animationBehavior = .none
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary]
        isReleasedWhenClosed = false

        let view = PillView(frame: NSRect(origin: .zero, size: frame.size))
        view.onClick = { [weak self] in self?.onClick?() }
        view.wantsLayer = true
        view.layer?.backgroundColor = color.cgColor
        let mask = CAShapeLayer()
        let rect = view.bounds, r = min(radius, rect.height / 2)
        let path = CGMutablePath()
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + r))
        path.addArc(tangent1End: CGPoint(x: rect.maxX, y: rect.minY), tangent2End: CGPoint(x: rect.maxX - r, y: rect.minY), radius: r)
        path.addLine(to: CGPoint(x: rect.minX + r, y: rect.minY))
        path.addArc(tangent1End: CGPoint(x: rect.minX, y: rect.minY), tangent2End: CGPoint(x: rect.minX, y: rect.minY + r), radius: r)
        path.closeSubpath()
        mask.path = path
        view.layer?.mask = mask

        icon.frame = NSRect(x: 16, y: (frame.height - 18) / 2, width: 18, height: 18)
        icon.imageScaling = .scaleProportionallyUpOrDown
        view.addSubview(icon)
        cup.image = Self.image("cup.and.saucer")
        cup.contentTintColor = .systemOrange
        cup.imageScaling = .scaleProportionallyUpOrDown
        cup.frame = icon.frame
        cup.wantsLayer = true
        cup.isHidden = true
        view.addSubview(cup)
        text.font = .monospacedDigitSystemFont(ofSize: 13, weight: .semibold)
        text.alignment = .right
        text.frame = NSRect(x: frame.width - Self.wing, y: (frame.height - 18) / 2, width: Self.wing - 14, height: 18)
        view.addSubview(text)
        contentView = view
    }

    private static func image(_ symbol: String) -> NSImage? {
        NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 13, weight: .semibold))
    }

    func show(_ live: IslandActions.Live, awakeEnding: Bool) {
        icon.image = live.symbol.flatMap(Self.image)
        icon.contentTintColor = live.isRecording ? .systemRed : live.alert ? .systemOrange : .systemOrange.withAlphaComponent(0.95)
        text.stringValue = live.text
        text.textColor = live.alert ? .systemOrange : .white
        // On its own it takes the icon's place; next to a timer or stopwatch it follows it.
        cup.frame.origin.x = icon.frame.minX + (live.symbol == nil ? 0 : 24)
        blink(awakeEnding)
        guard !isShowing else { return }
        isShowing = true
        contentView?.alphaValue = 1
        orderFrontRegardless()
    }

    /// Fades out: away from the camera nothing stays in its place.
    func leave() {
        guard isShowing else { return }
        isShowing = false
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.2
            contentView?.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                if let self, !self.isShowing { self.orderOut(nil) }
            }
        })
    }

    override func orderOut(_ sender: Any?) {
        isShowing = false
        super.orderOut(sender)
    }

    /// Core Animation fades it, so nothing here runs per frame.
    private func blink(_ on: Bool) {
        cup.isHidden = !on
        guard on, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            cup.layer?.removeAnimation(forKey: "blink")
            return
        }
        guard cup.layer?.animation(forKey: "blink") == nil else { return }
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 1
        fade.toValue = 0.15
        fade.duration = 0.5
        fade.autoreverses = true
        fade.repeatCount = .infinity
        fade.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        fade.isRemovedOnCompletion = false
        cup.layer?.add(fade, forKey: "blink")
    }
}

private final class PillView: NSView {
    var onClick: (() -> Void)?
    override func mouseUp(with event: NSEvent) { onClick?() }
}


extension NSScreen {
    /// The display's id, which stays the same while it is connected.
    var displayID: CGDirectDisplayID {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }
}

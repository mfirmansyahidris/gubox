import AppKit
import LookoutKit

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

    private var hitWindow: NSPanel?
    private var hoverView: NotchHoverView?
    private var panel: IslandPanel?
    private var shape: CAShapeLayer?
    private var light: IslandLight?
    /// Everything under the notch; it fades in once the shape has landed.
    private var body: NSView?
    private var band: TabIconBand?
    private var contentHost: NSView?
    private var pill: LivePill?
    /// Each tab's view, made the first time it shows. Survives rebuilding the panel, so a
    /// settings change keeps the shell session, the note and the shelf.
    private var contents: [IslandTabKind: IslandContent] = [:]
    private var selectedTab: IslandTabKind?
    /// Something new happened in this tab since the user last left it: the island opens
    /// on it, until the user picks another tab.
    private var pendingTab: IslandTabKind?
    private var keyMonitor: Any?
    private let actions = IslandActions()
    private let clipboard = ClipboardWatcher()
    private var hinting = false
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

    private var islandSize = NSSize(width: 760, height: 380)
    private static let width: CGFloat = 760
    private static let contentHeight: CGFloat = 270
    /// The terminal or the launcher, whichever the user picked last.
    private static let homeTabKey = "island.homeTab"
    /// Room around the island so the light along its sides and bottom is not cut off.
    private let margin: CGFloat = 16

    init(settings: IslandSettings) {
        self.settings = settings
        super.init()
    }

    func start() {
        actions.onChange = { [weak self] in self?.actionsChanged() }
        actions.onTimerFinished = { [weak self] in self?.noteActivity(in: .features) }
        installHitWindow()
        updateHotKey()
        updateClipboard()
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

    // MARK: Settings

    private func settingsChanged(from old: IslandSettings) {
        if !settings.isEnabled, isOpen { close() }
        installHitWindow()
        configure(hoverView)
        updateHotKey()
        updateClipboard()
        (contents[.terminal] as? TerminalContent)?.apply(settings)
        if settings.buttons != old.buttons || settings.color != old.color {
            contents[.features]?.view.removeFromSuperview()
            contents[.features] = nil
        }
        // A tab switched off lets go of what it holds.
        for kind in contents.keys where !settings.visibleTabs.contains(kind) {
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
        installHitWindow()
        if !isOpen { discardPanel() }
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
        if settings.isEnabled, settings.visibleTabs.contains(.clipboard) {
            clipboard.start()
        } else {
            clipboard.stop()
            clipboard.clear()
        }
    }

    private func configure(_ view: NotchHoverView?) {
        view?.delay = settings.hoverDelay
        view?.opensOnHover = settings.trigger == .hover
        view?.hints = settings.trigger == .click && settings.hoverHint && settings.lightEnabled
        view?.acceptsFiles = settings.visibleTabs.contains(.shelf)
    }

    // MARK: Geometry, in the island's own coordinates (origin bottom left)

    private var notchShape: NSRect {
        NSRect(x: (islandSize.width - notch.width) / 2, y: islandSize.height - notch.height,
               width: notch.width, height: notch.height)
    }

    /// The notch widened to the island's width, still one notch high.
    private var wideShape: NSRect {
        NSRect(x: 0, y: islandSize.height - notch.height, width: islandSize.width, height: notch.height)
    }

    private var fullShape: NSRect { NSRect(origin: .zero, size: islandSize) }

    private var notchRadius: CGFloat { settings.bottomRadius }
    private var openRadius: CGFloat { max(settings.bottomRadius * 1.6, 14) }

    /// Square top corners (they meet the screen edge), rounded bottom ones.
    private func path(_ rect: NSRect, radius: CGFloat) -> CGPath {
        let r = min(radius, rect.height / 2, rect.width / 2)
        let path = CGMutablePath()
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + r))
        path.addArc(tangent1End: CGPoint(x: rect.maxX, y: rect.minY), tangent2End: CGPoint(x: rect.maxX - r, y: rect.minY), radius: r)
        path.addLine(to: CGPoint(x: rect.minX + r, y: rect.minY))
        path.addArc(tangent1End: CGPoint(x: rect.minX, y: rect.minY), tangent2End: CGPoint(x: rect.minX, y: rect.minY + r), radius: r)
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
            let springAnimation = CASpringAnimation(keyPath: "path")
            springAnimation.mass = 1
            springAnimation.stiffness = 260
            springAnimation.damping = 22
            springAnimation.duration = springAnimation.settlingDuration
            animation = springAnimation
        } else {
            animation = CABasicAnimation(keyPath: "path")
            animation.duration = duration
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

    // MARK: Open and close

    func open() {
        guard !isOpen, let screen = NotchGeometry.screen else { return }
        isOpen = true
        let panel = self.panel ?? makePanel(on: screen)
        self.panel = panel
        previousApp = NSWorkspace.shared.frontmostApplication
        setContent(alpha: 0, duration: 0)
        panel.alphaValue = 1
        panel.contentView?.layer?.sublayerTransform = CATransform3DIdentity
        // Opened by a click while the hint lights the notch: carry on from that light
        // instead of starting the light's intro again.
        let litByHint = hinting
        if !litByHint { light?.hide() }
        panel.orderFrontRegardless()
        panel.makeKey()
        NSApp.activate()
        hinting = false
        hintEnding = false
        pill?.orderOut(nil)
        if let kind = openingTab { show(kind) }
        startKeyMonitor()

        switch animation {
        case .grow:
            // Light on the notch, widen, drop with a spring; the text and the light
            // settle as it lands.
            shape?.path = path(notchShape, radius: notchRadius)
            lightIntro(on: notchShape, radius: notchRadius, skip: litByHint) { [weak self] in
                guard let self, self.isOpen else { return }
                self.light?.lightWholeEdge()
                self.morph(to: self.wideShape, radius: self.notchRadius, duration: 0.16, spring: false) {
                    guard self.isOpen else { return }
                    self.morph(to: self.fullShape, radius: self.openRadius, duration: 0, spring: true)
                    self.after(0.18) { self.setContent(alpha: 1, duration: 0.15) }
                    self.after(0.45) { self.light?.fade(to: 0, duration: 0.4) }
                }
            }
        case .slide:
            shape?.path = path(fullShape, radius: openRadius)
            light?.place(fullShape, radius: openRadius)
            animateTransform(from: slidUp, to: CATransform3DIdentity, duration: 0, spring: true)
            lightIntro(on: fullShape, radius: openRadius, skip: litByHint) { [weak self] in
                self?.after(0.15) { self?.light?.fade(to: 0, duration: 0.4) }
            }
            after(0.2) { self.setContent(alpha: 1, duration: 0.15) }
        case .fade:
            shape?.path = path(fullShape, radius: openRadius)
            light?.place(fullShape, radius: openRadius)
            panel.alphaValue = 0
            NSAnimationContext.runAnimationGroup { $0.duration = 0.2; panel.animator().alphaValue = 1 }
            if !reduceMotion {
                animateTransform(from: shrunk, to: CATransform3DIdentity, duration: 0, spring: true)
            }
            setContent(alpha: 1, duration: 0.2)
            lightIntro(on: fullShape, radius: openRadius, skip: litByHint) { [weak self] in
                self?.after(0.1) { self?.light?.fade(to: 0, duration: 0.4) }
            }
        }
    }

    /// Plays the opening in reverse. `restoreFocus`: false when the user already moved
    /// focus somewhere else.
    func close(restoreFocus: Bool = true) {
        guard isOpen else { return }
        isOpen = false
        if restoreFocus, let previousApp, previousApp != NSRunningApplication.current {
            previousApp.activate()
        }
        let showsLight = settings.lightEnabled && !reduceMotion
        light?.place(fullShape, radius: openRadius)
        if showsLight { light?.fade(to: 1, duration: 0.15) }
        setContent(alpha: 0, duration: 0.1)

        switch animation {
        case .grow:
            morph(to: wideShape, radius: notchRadius, duration: 0.22, spring: false) { [weak self] in
                guard let self, !self.isOpen else { return }
                self.morph(to: self.notchShape, radius: self.notchRadius, duration: 0.16, spring: false) {
                    guard !self.isOpen else { return }
                    self.lightIntro(on: self.notchShape, radius: self.notchRadius, reverse: true) {
                        self.finishClosing()
                    }
                }
            }
        case .slide:
            after(0.1) {
                guard !self.isOpen else { return }
                self.animateTransform(from: CATransform3DIdentity, to: self.slidUp, duration: 0.25, spring: false) {
                    self.finishClosing()
                }
            }
        case .fade:
            if !reduceMotion {
                animateTransform(from: CATransform3DIdentity, to: shrunk, duration: 0.2, spring: false)
            }
            NSAnimationContext.runAnimationGroup({ $0.duration = 0.2; panel?.animator().alphaValue = 0 }) {
                MainActor.assumeIsolated { self.finishClosing() }
            }
        }
    }

    private func finishClosing() {
        guard !isOpen else { return }
        light?.hide()
        panel?.orderOut(nil)
        if let selectedTab { contents[selectedTab]?.didHide() }
        stopKeyMonitor()
        updatePill()
        if needsRebuild {
            needsRebuild = false
            discardPanel()
        }
    }

    // MARK: Transforms for slide and fade

    /// Everything moved up off the screen.
    private var slidUp: CATransform3D {
        CATransform3DMakeTranslation(0, islandSize.height + margin, 0)
    }

    /// Slightly smaller, around the top centre.
    private var shrunk: CATransform3D {
        let centre = margin + islandSize.width / 2
        let top = margin + islandSize.height
        var transform = CATransform3DMakeTranslation(centre, top, 0)
        transform = CATransform3DScale(transform, 0.92, 0.92, 1)
        return CATransform3DTranslate(transform, -centre, -top, 0)
    }

    private func animateTransform(from: CATransform3D, to: CATransform3D, duration: CFTimeInterval, spring: Bool,
                                  completion: (@MainActor () -> Void)? = nil) {
        guard let layer = panel?.contentView?.layer else { completion?(); return }
        CATransaction.begin()
        CATransaction.setCompletionBlock { MainActor.assumeIsolated { completion?() } }
        let animation: CABasicAnimation
        if spring {
            let springAnimation = CASpringAnimation(keyPath: "sublayerTransform")
            springAnimation.stiffness = 260
            springAnimation.damping = 24
            springAnimation.duration = springAnimation.settlingDuration
            animation = springAnimation
        } else {
            animation = CABasicAnimation(keyPath: "sublayerTransform")
            animation.duration = duration
            animation.timingFunction = CAMediaTimingFunction(controlPoints: 0.4, 0, 1, 1)
        }
        animation.fromValue = NSValue(caTransform3D: from)
        animation.toValue = NSValue(caTransform3D: to)
        layer.sublayerTransform = to
        layer.add(animation, forKey: "move")
        CATransaction.commit()
    }

    private func setContent(alpha: CGFloat, duration: TimeInterval) {
        guard duration > 0 else {
            body?.alphaValue = alpha
            return
        }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = duration
            body?.animator().alphaValue = alpha
        }
    }

    private func after(_ seconds: TimeInterval, _ work: @escaping @MainActor () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) {
            MainActor.assumeIsolated { work() }
        }
    }

    // MARK: Windows

    /// A transparent window over the notch: opens the island on hover, toggles it on click.
    /// It sits above the island, so clicking the notch also closes it.
    private func installHitWindow() {
        guard settings.isEnabled, let screen = NotchGeometry.screen else {
            // Switched off: the notch does nothing at all.
            hitWindow?.orderOut(nil)
            hitWindow = nil
            hoverView = nil
            return
        }
        notch = NotchGeometry.frame(for: settings, on: screen)
        // Taking clicks can't be undone on a window, so a change of trigger replaces it.
        if let hitWindow, hitTakesClicks != takesClicks {
            hitWindow.orderOut(nil)
            self.hitWindow = nil
            hoverView = nil
        }
        if let hitWindow {
            hitWindow.setFrame(notch, display: true)
            hoverView?.frame = NSRect(origin: .zero, size: notch.size)
            return
        }
        let hit = NSPanel(contentRect: notch, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        hit.level = NSWindow.Level(NSWindow.Level.statusBar.rawValue + 1)
        hit.backgroundColor = .clear
        hit.isOpaque = false
        hit.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary]
        // A window with nothing drawn lets clicks through to what is below it (pointer
        // tracking still works). Only the click trigger needs the clicks; otherwise they
        // keep reaching the menu bar and nothing changes focus.
        if takesClicks { hit.ignoresMouseEvents = false }
        hitTakesClicks = takesClicks
        let view = NotchHoverView(frame: NSRect(origin: .zero, size: notch.size))
        configure(view)
        view.onHover = { [weak self] in self?.open() }
        view.onHint = { [weak self] in self?.showHint() }
        view.onHintEnd = { [weak self] in self?.endHint() }
        view.onFileDrag = { [weak self] in self?.openShelf() }
        view.onFileDrop = { [weak self] urls in
            self?.openShelf()
            (self?.contents[.shelf] as? ShelfContent)?.add(urls)
        }
        view.target = self
        view.action = #selector(toggle)
        hit.contentView = view
        hit.orderFrontRegardless()
        hitWindow = hit
        hoverView = view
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
    private let gap: CGFloat = 8
    private let bottomPadding: CGFloat = 14

    private func makePanel(on screen: NSScreen) -> IslandPanel {
        let tabs = settings.tabs.filter(\.isVisible)
        let height = notch.height + gap + (tabs.isEmpty ? 24 : Self.contentHeight) + bottomPadding
        islandSize = NSSize(width: Self.width, height: height)

        let windowSize = NSSize(width: islandSize.width + 2 * margin, height: islandSize.height + margin)
        let origin = NSPoint(x: screen.frame.midX - windowSize.width / 2, y: screen.frame.maxY - windowSize.height)
        let panel = IslandPanel(
            contentRect: NSRect(origin: origin, size: windowSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: false
        )
        panel.level = .statusBar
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
        let island = NSView(frame: NSRect(origin: NSPoint(x: margin, y: margin), size: islandSize))
        island.wantsLayer = true
        island.layer?.backgroundColor = settings.color.nsColor.cgColor
        let shape = CAShapeLayer()
        shape.path = path(notchShape, radius: notchRadius)
        island.layer?.mask = shape
        self.shape = shape

        // Everything inside fades in once the shape has landed.
        let body = NSView(frame: NSRect(origin: .zero, size: islandSize))
        island.addSubview(body)
        self.body = body

        let band = TabIconBand(frame: NSRect(x: 0, y: islandSize.height - notch.height, width: islandSize.width, height: notch.height),
                               tabs: tabs)
        band.onSelect = { [weak self] in self?.pick($0) }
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
            body.addSubview(host)
            contentHost = host
        }
        root.addSubview(island)

        // The light sits above the island, unclipped.
        let light = IslandLight(settings: settings, frame: island.frame)
        root.layer?.addSublayer(light.layer)
        self.light = light

        panel.contentView = root
        return panel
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
            made = FeaturesContent(actions: actions, kinds: settings.visibleButtons, background: settings.color.nsColor)
        case .shelf:
            let shelf = ShelfContent()
            shelf.onAdd = { [weak self] in self?.noteActivity(in: .shelf) }
            made = shelf
        case .note:
            let note = NoteContent()
            note.onEdit = { [weak self] in self?.noteActivity(in: .note) }
            made = note
        case .clipboard: made = ClipboardContent(watcher: clipboard)
        case .launcher: made = LauncherContent()
        case .snippets:
            let snippets = SnippetsContent()
            snippets.onAdd = { [weak self] in self?.noteActivity(in: .snippets) }
            made = snippets
        case .screenshots: made = ScreenshotsContent()
        case .agenda: made = AgendaContent()
        case .reminders: made = RemindersContent()
        case .nowPlaying: made = NowPlayingContent()
        }
        contents[kind] = made
        return made
    }

    /// The tab to open on: one with something new, else the home tab (the terminal or
    /// the launcher, whichever was picked last), else the first one.
    private var openingTab: IslandTabKind? {
        let tabs = settings.visibleTabs
        if let pendingTab, tabs.contains(pendingTab) { return pendingTab }
        let home = UserDefaults.standard.string(forKey: Self.homeTabKey).flatMap(IslandTabKind.init(rawValue:))
        if let home, tabs.contains(home) { return home }
        return tabs.first { $0.isHome } ?? tabs.first
    }

    /// The user picked a tab: what was new elsewhere counts as seen.
    private func pick(_ kind: IslandTabKind) {
        if kind != pendingTab { pendingTab = nil }
        if kind.isHome { UserDefaults.standard.set(kind.rawValue, forKey: Self.homeTabKey) }
        show(kind)
    }

    /// Something new in a tab, such as a dropped file or a timer that ran out.
    private func noteActivity(in kind: IslandTabKind) {
        guard settings.visibleTabs.contains(kind) else { return }
        // Already looking at it: nothing to point at.
        if isOpen, selectedTab == kind { pendingTab = kind; return }
        pendingTab = kind
        band?.mark(kind)
    }

    /// Puts a tab's view in the island and gives it the keyboard.
    private func show(_ kind: IslandTabKind) {
        guard let contentHost else { return }
        if let selectedTab, selectedTab != kind { contents[selectedTab]?.didHide() }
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

    /// Files dragged onto the notch: open on the shelf.
    private func openShelf() {
        guard settings.visibleTabs.contains(.shelf) else { return }
        pendingTab = .shelf
        if !isOpen { open() }
        if selectedTab != .shelf { show(.shelf) }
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
        guard !isOpen, !reduceMotion, let screen = NotchGeometry.screen else { return }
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
        shape?.path = path(notchShape, radius: notchRadius)
        setContent(alpha: 0, duration: 0)
        panel.contentView?.layer?.sublayerTransform = CATransform3DIdentity
        panel.alphaValue = 1
        light?.hide()
        panel.orderFrontRegardless()
        light?.intro(on: notchShape, radius: notchRadius) { [weak self] in self?.holdHint() }
    }

    /// The intro has run: keep the whole edge lit until the pointer leaves.
    private func holdHint() {
        guard hinting, !hintEnding, !isOpen else { return }
        light?.lightWholeEdge()
    }

    /// The pointer left the notch: the light goes out the way it came.
    private func endHint() {
        guard hinting, !hintEnding, !isOpen else { return }
        hintEnding = true
        light?.intro(on: notchShape, radius: notchRadius, reverse: true) { [weak self] in
            guard let self, self.hinting, self.hintEnding, !self.isOpen else { return }
            self.hinting = false
            self.hintEnding = false
            self.light?.hide()
            self.panel?.orderOut(nil)
        }
    }

    private func actionsChanged() {
        (contents[.features] as? FeaturesContent)?.refresh()
        updatePill()
    }

    /// The timer or stopwatch beside the notch while the island is closed.
    private func updatePill() {
        guard settings.isEnabled, !isOpen, let live = actions.live, let screen = NotchGeometry.screen else {
            pill?.orderOut(nil)
            return
        }
        let pill = self.pill ?? LivePill(notch: notch, screen: screen, color: settings.color.nsColor, radius: notchRadius)
        pill.onClick = { [weak self] in self?.open() }
        self.pill = pill
        pill.show(symbol: live.symbol, text: live.text, alert: live.alert)
    }

    // MARK: NSWindowDelegate

    nonisolated func windowDidResignKey(_ notification: Notification) {
        MainActor.assumeIsolated {
            if isOpen, settings.closeOnFocusLoss { close(restoreFocus: false) }
        }
    }
}

/// A borderless panel that can take keyboard focus.
final class IslandPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

/// The notch area: toggles the island on click, opens it (or shows the hint) when the
/// pointer rests on it, and takes files dragged onto it for the shelf.
@MainActor
final class NotchHoverView: NSButton {
    var onHover: (() -> Void)?
    var onHint: (() -> Void)?
    /// The pointer left the notch after a hint.
    var onHintEnd: (() -> Void)?
    var onFileDrag: (() -> Void)?
    var onFileDrop: (([URL]) -> Void)?
    var delay: TimeInterval = 0.15
    var opensOnHover = false
    var hints = true
    var acceptsFiles = true {
        didSet { registerForDraggedTypes(acceptsFiles ? [.fileURL] : []) }
    }
    private var pending: DispatchWorkItem?

    override init(frame: NSRect) {
        super.init(frame: frame)
        isBordered = false
        title = ""
        registerForDraggedTypes([.fileURL])
    }

    required init?(coder: NSCoder) { nil }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways], owner: self))
    }

    // The wait means passing over the notch on the way to the menu bar does nothing.
    // Lookout Island is never the active app when the notch is clicked; without this,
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
    private let icon = NSImageView()
    private let text = NSTextField(labelWithString: "")
    private static let wing: CGFloat = 74

    init(notch: NSRect, screen: NSScreen, color: NSColor, radius: CGFloat) {
        let frame = NSRect(x: notch.minX - Self.wing, y: notch.minY, width: notch.width + 2 * Self.wing, height: notch.height)
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = .statusBar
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
        text.font = .monospacedDigitSystemFont(ofSize: 13, weight: .semibold)
        text.alignment = .right
        text.frame = NSRect(x: frame.width - Self.wing, y: (frame.height - 18) / 2, width: Self.wing - 14, height: 18)
        view.addSubview(text)
        contentView = view
    }

    func show(symbol: String, text value: String, alert: Bool) {
        let tint: NSColor = alert ? .systemOrange : .systemOrange.withAlphaComponent(0.95)
        icon.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 13, weight: .semibold))
        icon.contentTintColor = tint
        text.stringValue = value
        text.textColor = alert ? .systemOrange : .white
        if !isVisible { orderFrontRegardless() }
    }
}

private final class PillView: NSView {
    var onClick: (() -> Void)?
    override func mouseUp(with event: NSEvent) { onClick?() }
}


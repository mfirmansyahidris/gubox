import AppKit
import Carbon.HIToolbox
import GuBoxKit

/// Presentation tools: a clear window over the screen to draw on, and the toolbar beside
/// the camera. The windows never take the keyboard, so the slides' own keys keep
/// working; with no drawing tool chosen, clicks go to the app below too. Nothing exists
/// while it is off.
@MainActor
final class PresentController {
    static let canvasLevel = NSWindow.Level(NSWindow.Level.statusBar.rawValue + 1)
    static let toolbarLevel = NSWindow.Level(NSWindow.Level.statusBar.rawValue + 2)
    private static let askedKey = "island.present.zoomAsked"

    var onEnd: (() -> Void)?
    /// Until the toolbar is back in the notch.
    var isActive: Bool { toolbar != nil }
    /// The closed notch's width, wider while a timer shows beside it.
    var closedWidth: () -> CGFloat = { 0 }

    private var window: NSPanel?
    private var canvas: PresentCanvas?
    private var toolbar: PresentToolbar?
    private var screen: NSScreen?
    private var zoom: ScreenZoom?
    private let escape = HotKey(id: 2, key: kVK_Escape, modifiers: 0)
    private var monitors: [Any] = []
    private var hint: NSView?

    private var tool: PresentTool? = .pen
    private var color = 0
    private var effects: Set<PresentToolbar.Effect> = []

    func start(on screen: NSScreen, notch: NSRect, color background: NSColor, radius: CGFloat, ear: CGFloat, pace: Double) {
        guard !isActive else { return }
        self.screen = screen
        tool = .pen
        color = 0
        effects = []

        let window = NSPanel(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.level = Self.canvasLevel
        window.animationBehavior = .none
        window.backgroundColor = .clear
        window.isOpaque = false
        window.hasShadow = false
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary]
        window.isReleasedWhenClosed = false
        let canvas = PresentCanvas(frame: NSRect(origin: .zero, size: screen.frame.size), backing: screen.backingScaleFactor)
        window.contentView = canvas
        window.setFrame(screen.frame, display: false)
        self.window = window
        self.canvas = canvas

        let gap = NotchGeometry.detectedSize(on: screen) == nil ? 12 : notch.width
        let toolbar = PresentToolbar(notch: notch, gap: gap, color: background, radius: radius, ear: ear, pace: pace)
        toolbar.onTool = { [weak self] tool in
            guard let self else { return }
            // The chosen one again: no tool, so the pointer works the app below.
            self.tool = self.tool == tool ? nil : tool
            self.update()
        }
        toolbar.onColor = { [weak self] index in
            self?.color = index
            self?.update()
        }
        toolbar.onEffect = { [weak self] in self?.toggle($0) }
        toolbar.onUndo = { [weak self] in self?.canvas?.undo() }
        toolbar.onClear = { [weak self] in self?.canvas?.clear() }
        toolbar.onDone = { [weak self] in self?.end() }
        self.toolbar = toolbar

        escape.register { [weak self] in self?.stepBack() }
        update()
        window.orderFrontRegardless()
        toolbar.open(from: closedWidth())
    }

    /// Escape: first what is drawn goes, then the pointer effects and zoom, and with a
    /// clean screen the toolbar.
    private func stepBack() {
        if canvas?.hasInk == true {
            canvas?.clear()
        } else if !effects.isEmpty {
            if effects.contains(.zoom) { stopZoom() }
            effects = []
            update()
        } else {
            end()
        }
    }

    /// Everything drawn fades while the toolbar goes back into the notch.
    func end(animated: Bool = true) {
        guard let toolbar else { return }
        if let window {
            stopTools()
            fadeOut(window, animated: animated)
            self.window = nil
            canvas = nil
            if animated {
                toolbar.close(to: closedWidth()) { [weak self] in self?.finish(toolbar, animated: true) }
            }
        }
        if !animated { finish(toolbar, animated: false) }
    }

    private func fadeOut(_ window: NSPanel, animated: Bool) {
        window.ignoresMouseEvents = true
        guard animated else { window.orderOut(nil); return }
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.18
            window.animator().alphaValue = 0
        }, completionHandler: { MainActor.assumeIsolated { window.orderOut(nil) } })
    }

    /// Once, whether the animation ended or was cut short.
    private func finish(_ closed: PresentToolbar, animated: Bool) {
        guard toolbar === closed else { return }
        toolbar = nil
        screen = nil
        // What shows in the closed notch's place comes first, so nothing blinks.
        onEnd?()
        if animated { closed.vanish() } else { closed.orderOut(nil) }
    }

    private func stopTools() {
        escape.unregister()
        zoom?.stop()
        zoom = nil
        stopFollowing()
        hint = nil
    }

    private func update() {
        guard let canvas else { return }
        canvas.tool = tool
        canvas.color = PresentToolbar.colors[color].color
        window?.ignoresMouseEvents = tool == nil
        canvas.showsRing = effects.contains(.ring)
        canvas.showsSpot = effects.contains(.spot)
        toolbar?.update(tool: tool, color: color, effects: effects)
        if effects.isEmpty { stopFollowing() } else { startFollowing() }
        follow()
    }

    // MARK: Pointer

    private var pointer: CGPoint {
        let mouse = NSEvent.mouseLocation, origin = screen?.frame.origin ?? .zero
        return CGPoint(x: mouse.x - origin.x, y: mouse.y - origin.y)
    }

    private func follow() { canvas?.follow(pointer) }

    /// Watches the pointer, here and over other apps, only while an effect follows it.
    /// Mouse movement, unlike keys, needs no permission.
    private func startFollowing() {
        guard monitors.isEmpty else { return }
        let events: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged, .rightMouseDragged]
        window?.acceptsMouseMovedEvents = true
        toolbar?.acceptsMouseMovedEvents = true
        if let monitor = NSEvent.addGlobalMonitorForEvents(matching: events, handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.follow() }
        }) { monitors.append(monitor) }
        if let monitor = NSEvent.addLocalMonitorForEvents(matching: events, handler: { [weak self] event in
            MainActor.assumeIsolated { self?.follow() }
            return event
        }) { monitors.append(monitor) }
    }

    private func stopFollowing() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
    }

    // MARK: Effects

    private func toggle(_ effect: PresentToolbar.Effect) {
        if effects.contains(effect) {
            effects.remove(effect)
            if effect == .zoom { stopZoom() }
        } else if effect != .zoom || startZoom() {
            effects.insert(effect)
        }
        update()
    }

    private func startZoom() -> Bool {
        guard ScreenZoom.isAllowed else {
            askForScreenRecording()
            return false
        }
        guard let screen else { return false }
        let zoom = ScreenZoom()
        zoom.onPicture = { [weak self] picture in
            guard let self else { return }
            self.canvas?.show(picture, at: self.pointer)
        }
        zoom.onStop = { [weak self] in
            guard let self else { return }
            self.effects.remove(.zoom)
            self.stopZoom()
            self.update()
        }
        zoom.start(display: screen.displayID, size: screen.frame.size, scale: screen.backingScaleFactor)
        self.zoom = zoom
        return true
    }

    private func stopZoom() {
        zoom?.stop()
        zoom = nil
        canvas?.endZoom()
    }

    /// The first time macOS asks by itself; after that only its settings can allow it.
    /// The drawing tool is put down so the pointer reaches macOS's window.
    private func askForScreenRecording() {
        tool = nil
        if UserDefaults.standard.bool(forKey: Self.askedKey) {
            IslandUI.openPrivacySettings("Privacy_ScreenCapture")
        } else {
            UserDefaults.standard.set(true, forKey: Self.askedKey)
            CGRequestScreenCaptureAccess()
        }
        showHint(L10n.Present.zoomPermission)
    }

    /// A line of text under the toolbar, for a few seconds.
    private func showHint(_ text: String) {
        guard let canvas, let toolbar, let screen else { return }
        hint?.removeFromSuperview()
        let label = IslandUI.label(text, size: 13, color: .white)
        label.sizeToFit()
        let size = NSSize(width: label.frame.width + 28, height: label.frame.height + 16)
        let bubble = NSView(frame: NSRect(x: toolbar.frame.midX - screen.frame.minX - size.width / 2,
                                          y: toolbar.frame.minY - screen.frame.minY - size.height - 10,
                                          width: size.width, height: size.height))
        bubble.wantsLayer = true
        bubble.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.85).cgColor
        bubble.layer?.cornerRadius = 10
        label.setFrameOrigin(NSPoint(x: 14, y: 8))
        bubble.addSubview(label)
        canvas.addSubview(bubble)
        hint = bubble
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak self, weak bubble] in
            bubble?.removeFromSuperview()
            if self?.hint === bubble { self?.hint = nil }
        }
    }
}

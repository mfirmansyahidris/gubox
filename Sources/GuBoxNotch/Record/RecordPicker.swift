import AppKit
import Carbon.HIToolbox
import GuBoxKit

/// Choosing the part of the screen, or the window, to record: every screen is dimmed but for
/// what is chosen. Its windows never take the keyboard, and nothing exists while it is off.
@MainActor
final class RecordPicker {
    private var panels: [NSPanel] = []
    private let escape = HotKey(id: 3, key: kVK_Escape, modifiers: 0)
    var isActive: Bool { !panels.isEmpty }
    private var views: [RecordPickerView] { panels.compactMap { $0.contentView as? RecordPickerView } }

    /// `pick` is called once the dimmed windows are gone; Escape calls nothing.
    func start(_ source: RecordSource, then pick: @escaping (RecordTarget) -> Void) {
        cancel()
        for screen in NSScreen.screens {
            let view = RecordPickerView(source: source, screen: screen)
            view.onPick = { [weak self] target in
                // Once the click is over: its window goes.
                DispatchQueue.main.async {
                    self?.cancel()
                    pick(target)
                }
            }
            // One area at a time.
            view.onBegin = { [weak self, weak view] in
                for other in self?.views ?? [] where other !== view { other.clear() }
            }

            let panel = NSPanel(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            panel.level = PresentController.canvasLevel
            panel.animationBehavior = .none
            panel.backgroundColor = .clear
            panel.isOpaque = false
            panel.hasShadow = false
            panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary]
            panel.isReleasedWhenClosed = false
            panel.appearance = NSAppearance(named: .darkAqua)
            panel.contentView = view
            panel.setFrame(screen.frame, display: false)
            panels.append(panel)
        }
        escape.register { [weak self] in self?.cancel() }
        panels.forEach { $0.orderFrontRegardless() }
        views.forEach { $0.followPointer() }
    }

    func cancel() {
        escape.unregister()
        panels.forEach { $0.orderOut(nil) }
        panels = []
    }
}

/// One dimmed screen. Its coordinates start at the top left, as those of windows and
/// recordings do.
@MainActor
final class RecordPickerView: NSView {
    var onPick: ((RecordTarget) -> Void)?
    /// A new area is being drawn here.
    var onBegin: (() -> Void)?

    private let source: RecordSource
    private let screen: NSScreen
    /// Where this screen is among the screens, from the top left of the main one.
    private let origin: CGPoint
    /// The chosen area, or the window under the pointer.
    private(set) var box: CGRect? { didSet { place() } }
    private(set) var chosen: PickableWindow?

    /// Four plain layers round the box: they cost no memory, however large.
    private let shades = (0..<4).map { _ in CALayer() }
    private let edge = CALayer()
    private let label = PickerTag()
    private let hint = PickerTag()
    private lazy var record = RecordButton { [weak self] in self?.recordArea() }
    private var dragStart: CGPoint?
    private var boxBefore: CGRect?

    private var windows: [PickableWindow] = []
    private var windowsReadAt = Date.distantPast

    init(source: RecordSource, screen: NSScreen) {
        self.source = source
        self.screen = screen
        origin = CGDisplayBounds(screen.displayID).origin
        super.init(frame: NSRect(origin: .zero, size: screen.frame.size))
        wantsLayer = true
        // Not quite clear: a window's fully clear parts let clicks through.
        layer?.backgroundColor = NSColor.black.withAlphaComponent(0.01).cgColor
        for shade in shades {
            shade.backgroundColor = NSColor.black.withAlphaComponent(0.5).cgColor
            layer?.addSublayer(shade)
        }
        edge.borderColor = IslandUI.chosen.cgColor
        edge.borderWidth = 2
        layer?.addSublayer(edge)
        hint.text = source == .window ? L10n.Recorder.windowHint : L10n.Recorder.areaHint
        [label, hint, record].forEach(addSubview)
        hint.setFrameOrigin(NSPoint(x: (bounds.width - hint.frame.width) / 2, y: bounds.height - 120))
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
        place()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    func clear() {
        chosen = nil
        box = nil
    }

    // MARK: Pointer

    override func mouseMoved(with event: NSEvent) { point(at: convert(event.locationInWindow, from: nil)) }
    override func mouseExited(with event: NSEvent) { if source == .window { clear() } }

    /// Before the pointer moves for the first time.
    func followPointer() {
        let mouse = NSEvent.mouseLocation
        guard NSMouseInRect(mouse, screen.frame, false) else { return }
        point(at: CGPoint(x: mouse.x - screen.frame.minX, y: screen.frame.maxY - mouse.y))
    }

    private func point(at place: CGPoint) {
        guard source == .window else { return }
        // They may open, close and move meanwhile.
        if -windowsReadAt.timeIntervalSinceNow > 0.5 {
            windows = PickableWindow.onScreen()
            windowsReadAt = Date()
        }
        choose(from: windows, at: place)
    }

    /// The front window at `place`.
    func choose(from windows: [PickableWindow], at place: CGPoint) {
        let found = windows.first { $0.frame.contains(CGPoint(x: place.x + origin.x, y: place.y + origin.y)) }
        guard found != chosen else { return }
        chosen = found
        box = found?.frame.offsetBy(dx: -origin.x, dy: -origin.y)
    }

    override func mouseDown(with event: NSEvent) {
        guard source == .area else { return }
        boxBefore = box
        dragStart = convert(event.locationInWindow, from: nil)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let dragStart else { return }
        let end = convert(event.locationInWindow, from: nil)
        onBegin?()
        box = CGRect(x: min(dragStart.x, end.x), y: min(dragStart.y, end.y),
                     width: abs(end.x - dragStart.x), height: abs(end.y - dragStart.y)).integral.intersection(bounds)
    }

    override func mouseUp(with event: NSEvent) {
        if source == .window {
            point(at: convert(event.locationInWindow, from: nil))
            if let chosen { onPick?(.window(chosen.id)) }
        } else if dragStart != nil {
            dragStart = nil
            // A click, or too small to record: as it was.
            if let box, min(box.width, box.height) < RecordTarget.smallest { self.box = boxBefore } else { place() }
        }
    }

    private func recordArea() {
        if let box { onPick?(.area(box, on: screen)) }
    }

    // MARK: Looks

    private func place() {
        let hole = box?.intersection(bounds) ?? .zero
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        shades[0].frame = CGRect(x: 0, y: 0, width: bounds.width, height: hole.minY)
        shades[1].frame = CGRect(x: 0, y: hole.maxY, width: bounds.width, height: bounds.height - hole.maxY)
        shades[2].frame = CGRect(x: 0, y: hole.minY, width: hole.minX, height: hole.height)
        shades[3].frame = CGRect(x: hole.maxX, y: hole.minY, width: bounds.width - hole.maxX, height: hole.height)
        edge.isHidden = box == nil
        edge.frame = hole.insetBy(dx: -2, dy: -2)
        CATransaction.commit()

        label.isHidden = box == nil
        record.isHidden = box == nil || source == .window || dragStart != nil
        hint.isHidden = source == .area && box != nil
        guard box != nil else { return }
        if let chosen {
            label.text = L10n.Recorder.pickWindow(chosen.app)
            label.setFrameOrigin(NSPoint(x: hole.midX - label.frame.width / 2, y: hole.midY - label.frame.height / 2))
        } else {
            let size = RecordTarget.pixels(of: hole.size, scale: screen.backingScaleFactor)
            label.text = "\(size.width) × \(size.height)"
            // In the corner, or above a box too small for it.
            let fits = hole.width > label.frame.width + 40 && hole.height > label.frame.height + 40
            label.setFrameOrigin(NSPoint(x: hole.minX + (fits ? 10 : 0),
                                       y: fits ? hole.minY + 10 : max(8, hole.minY - label.frame.height - 10)))
        }
        let below = hole.maxY + 14, height = record.frame.height
        record.setFrameOrigin(NSPoint(x: min(max(hole.midX - record.frame.width / 2, 8), bounds.width - record.frame.width - 8),
                                      y: below + height + 14 <= bounds.height ? below : hole.maxY - height - 14))
    }
}

/// A short text on black, over the dimmed screen. Clicks go through it.
private final class PickerTag: NSView {
    private let label = IslandUI.label("", size: 13, weight: .medium)

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.withAlphaComponent(0.85).cgColor
        layer?.cornerRadius = 14
        label.translatesAutoresizingMaskIntoConstraints = true
        label.font = .monospacedDigitSystemFont(ofSize: 13, weight: .medium)
        addSubview(label)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    var text: String {
        get { label.stringValue }
        set {
            guard newValue != text else { return }
            label.stringValue = newValue
            label.sizeToFit()
            setFrameSize(NSSize(width: ceil(label.frame.width) + 28, height: 28))
            label.setFrameOrigin(NSPoint(x: 14, y: (28 - label.frame.height) / 2))
        }
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

/// The red button that starts a recording, in the notch and under a chosen area.
final class RecordButton: ClosureButton {
    override init(handler: @escaping () -> Void) {
        super.init(handler: handler)
        isBordered = false
        wantsLayer = true
        layer?.backgroundColor = NSColor(srgbRed: 0.86, green: 0.2, blue: 0.2, alpha: 1).cgColor
        layer?.cornerRadius = 16
        image = NSImage(systemSymbolName: "record.circle", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 14, weight: .medium))
        imagePosition = .imageLeading
        imageHugsTitle = true
        contentTintColor = .white
        attributedTitle = NSAttributedString(string: " " + L10n.Recorder.start, attributes: [
            .foregroundColor: NSColor.white, .font: NSFont.systemFont(ofSize: 14, weight: .medium)
        ])
        setAccessibilityLabel(L10n.Recorder.start)
        setFrameSize(intrinsicContentSize)
    }

    required init?(coder: NSCoder) { nil }

    override var intrinsicContentSize: NSSize { NSSize(width: ceil(super.intrinsicContentSize.width) + 32, height: 32) }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

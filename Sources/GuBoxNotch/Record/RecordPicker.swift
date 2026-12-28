import AppKit
import Carbon.HIToolbox
import GuBoxKit

/// Choosing the part of the screen, or the window, to record, on every screen dimmed. Its
/// windows never take the keyboard, and nothing exists while it is off.
@MainActor
final class RecordPicker {
    private var panels: [NSPanel] = []
    private let escape = HotKey(id: 3, key: kVK_Escape, modifiers: 0)
    var isActive: Bool { !panels.isEmpty }

    /// `pick` is called once the dimmed windows are gone; Escape calls nothing.
    func start(_ source: RecordSource, then pick: @escaping (RecordTarget) -> Void) {
        cancel()
        let picked: (RecordTarget) -> Void = { [weak self] target in
            // Once the click is over: its window goes.
            DispatchQueue.main.async {
                self?.cancel()
                pick(target)
            }
        }
        let screens = NSScreen.screens
        let windows = source == .window ? PickableWindow.onScreen() : []
        let shares = PickableWindow.split(windows, over: screens.map { CGDisplayBounds($0.displayID) })
        for (screen, share) in zip(screens, shares) {
            let panel = NSPanel(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            panel.level = PresentController.canvasLevel
            panel.animationBehavior = .none
            panel.backgroundColor = .clear
            panel.isOpaque = false
            panel.hasShadow = false
            panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary]
            panel.isReleasedWhenClosed = false
            panel.appearance = NSAppearance(named: .darkAqua)
            if source == .window {
                let view = WindowPickerView(share, on: screen.frame.size, scale: screen.backingScaleFactor, onPick: picked)
                panel.contentView = view
                view.loadPictures()
            } else {
                panel.contentView = areaView(on: screen, onPick: picked)
            }
            panel.setFrame(screen.frame, display: false)
            panels.append(panel)
        }
        escape.register { [weak self] in self?.cancel() }
        panels.forEach { $0.orderFrontRegardless() }
    }

    private func areaView(on screen: NSScreen, onPick: @escaping (RecordTarget) -> Void) -> AreaPickerView {
        let view = AreaPickerView(on: screen)
        view.onPick = { onPick(.area($0, on: screen)) }
        // One area at a time.
        view.onBegin = { [weak self, weak view] in
            for case let other as AreaPickerView in self?.panels.map(\.contentView) ?? [] where other !== view { other.clear() }
        }
        return view
    }

    func cancel() {
        escape.unregister()
        panels.forEach { $0.orderOut(nil) }
        panels = []
    }
}

/// A screen dimmed but for the area dragged on it. Its coordinates start at the top left, as
/// those of recordings do.
@MainActor
final class AreaPickerView: NSView {
    var onPick: ((CGRect) -> Void)?
    /// A new area is being drawn here.
    var onBegin: (() -> Void)?

    private let scale: CGFloat
    private(set) var box: CGRect? { didSet { place() } }

    /// Four plain layers round the box: they cost no memory, however large.
    private let shades = (0..<4).map { _ in CALayer() }
    private let edge = CALayer()
    private let label = PickerTag()
    private let hint = PickerTag()
    private lazy var record = RecordButton { [weak self] in
        if let box = self?.box { self?.onPick?(box) }
    }
    private var dragStart: CGPoint?
    private var boxBefore: CGRect?

    init(on screen: NSScreen) {
        scale = screen.backingScaleFactor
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
        hint.text = L10n.Recorder.areaHint
        [label, hint, record].forEach(addSubview)
        hint.setFrameOrigin(NSPoint(x: (bounds.width - hint.frame.width) / 2, y: bounds.height - 120))
        place()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    func clear() { box = nil }

    override func mouseDown(with event: NSEvent) {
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
        guard dragStart != nil else { return }
        dragStart = nil
        // A click, or too small to record: as it was.
        if let box, min(box.width, box.height) < RecordTarget.smallest { self.box = boxBefore } else { place() }
    }

    private func place() {
        let hole = box ?? .zero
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
        record.isHidden = box == nil || dragStart != nil
        hint.isHidden = box != nil
        guard box != nil else { return }
        let size = RecordTarget.pixels(of: hole.size, scale: scale)
        label.text = "\(size.width) × \(size.height)"
        // In the corner, or above a box too small for it.
        let fits = hole.width > label.frame.width + 40 && hole.height > label.frame.height + 40
        label.setFrameOrigin(NSPoint(x: hole.minX + (fits ? 10 : 0),
                                     y: fits ? hole.minY + 10 : max(8, hole.minY - label.frame.height - 10)))
        let below = hole.maxY + 14, height = record.frame.height
        record.setFrameOrigin(NSPoint(x: min(max(hole.midX - record.frame.width / 2, 8), bounds.width - record.frame.width - 8),
                                      y: below + height + 14 <= bounds.height ? below : hole.maxY - height - 14))
    }
}

/// A short text on black, over the dimmed screen. Clicks go through it.
final class PickerTag: NSView {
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

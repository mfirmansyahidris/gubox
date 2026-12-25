import AppKit
import GuBoxKit

/// The tools beside the camera, at the height of the notch: drawing on the left, pointer
/// effects and the rest on the right. A full-screen slide starts below it, so it covers
/// nothing of the slide. It widens out of the closed notch, and goes back into it.
@MainActor
final class PresentToolbar: NSPanel {
    enum Effect: CaseIterable { case ring, spot, zoom }

    static let colors: [(color: NSColor, name: String)] = [
        (.systemRed, L10n.Present.red), (.systemOrange, L10n.Present.orange), (.systemBlue, L10n.Present.blue)
    ]

    var onTool: ((PresentTool) -> Void)?
    var onColor: ((Int) -> Void)?
    var onEffect: ((Effect) -> Void)?
    var onUndo: (() -> Void)?
    var onClear: (() -> Void)?
    var onDone: (() -> Void)?

    private var tools: [(PresentTool, ToolButton)] = []
    private var swatches: [ToolButton] = []
    private var effects: [(Effect, ToolButton)] = []

    private let shape = CAShapeLayer()
    /// The same outline on the tools, so they are uncovered as it widens.
    private let toolsMask = CAShapeLayer()
    private let content = NSView()
    private let radius: CGFloat
    private let ear: CGFloat
    private let pace: Double
    /// The whole toolbar in the window, which has room on both sides for the spring.
    private let openRect: NSRect
    private static let room: CGFloat = 24
    private static let button: CGFloat = 30, padding: CGFloat = 12
    private static let wing = 7 * button + 2 * padding
    /// Where the tools split, on the screen.
    let middle: CGFloat
    /// The middle of the notch, in the window.
    private let notchMiddle: CGFloat

    /// Where the tools split and how wide apart they are there: at the notch, or round the
    /// camera when they would reach it.
    static func split(notch: NSRect, camera: NSRect?, room: ClosedRange<CGFloat>) -> (middle: CGFloat, gap: CGFloat) {
        let gap: CGFloat = 12, half = wing + gap / 2
        let middle = NSRect(x: notch.midX - half, y: 0, width: 2 * half, height: 1).moved(into: room).midX
        guard let camera, abs(middle - camera.midX) < half + camera.width / 2 else { return (middle, gap) }
        return (camera.midX, abs(notch.midX - camera.midX) < 1 ? notch.width : camera.width)
    }

    /// The tools split at `middle` on the screen; `gap` is the camera's width, or little
    /// without one. `pace` slows or speeds the animation, as the panel's.
    init(notch: NSRect, middle: CGFloat, gap: CGFloat, color: NSColor, radius: CGFloat, ear: CGFloat, pace: Double) {
        let size = Self.button, padding = Self.padding, wing = Self.wing
        let height = max(notch.height, 32)
        let side = Self.room + ear
        // Room for the tools and for the closed notch, with what may show beside it.
        let open = NSRect(x: (middle - gap / 2 - wing).rounded(), y: notch.maxY - height, width: gap + 2 * wing, height: height)
        let closed = NSRect(x: notch.minX, y: open.minY, width: notch.width, height: height).insetBy(dx: -LivePill.wing, dy: 0)
        let frame = open.union(closed).insetBy(dx: -side, dy: 0)
        openRect = open.offsetBy(dx: -frame.minX, dy: -frame.minY)
        self.middle = middle
        notchMiddle = notch.midX - frame.minX
        self.radius = radius
        self.ear = ear
        self.pace = pace
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = PresentController.toolbarLevel
        animationBehavior = .none
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary]
        isReleasedWhenClosed = false
        allowsToolTipsWhenApplicationIsInactive = true

        let view = NSView(frame: NSRect(origin: .zero, size: frame.size))
        view.wantsLayer = true
        shape.fillColor = color.cgColor
        view.layer?.addSublayer(shape)
        content.frame = view.bounds
        content.wantsLayer = true
        content.layer?.mask = toolsMask
        view.addSubview(content)
        contentView = view

        func place(_ button: ToolButton, _ index: Int, right: Bool) {
            let x = openRect.minX + (right ? wing + gap : 0) + padding + CGFloat(index) * size
            button.frame = NSRect(x: x, y: (height - size) / 2, width: size, height: size)
            content.addSubview(button)
        }
        let drawing: [(PresentTool, String, String)] = [
            (.pen, "pencil.tip", L10n.Present.pen), (.highlighter, "highlighter", L10n.Present.highlighter),
            (.arrow, "arrow.up.right", L10n.Present.arrow), (.box, "rectangle", L10n.Present.box)
        ]
        for (index, (tool, symbol, name)) in drawing.enumerated() {
            let button = ToolButton(symbol: symbol, name: name) { [weak self] in self?.onTool?(tool) }
            place(button, index, right: false)
            tools.append((tool, button))
        }
        for (index, choice) in Self.colors.enumerated() {
            let button = ToolButton(swatch: choice.color, name: choice.name) { [weak self] in self?.onColor?(index) }
            place(button, drawing.count + index, right: false)
            swatches.append(button)
        }
        let pointer: [(Effect, String, String)] = [
            (.ring, "cursorarrow.rays", L10n.Present.ring), (.spot, "circle.dashed.inset.filled", L10n.Present.spotlight),
            (.zoom, "plus.magnifyingglass", L10n.Present.zoom)
        ]
        for (index, (effect, symbol, name)) in pointer.enumerated() {
            let button = ToolButton(symbol: symbol, name: name) { [weak self] in self?.onEffect?(effect) }
            place(button, index, right: true)
            effects.append((effect, button))
        }
        // One place is left free, setting these apart from the switches.
        place(ToolButton(symbol: "arrow.uturn.backward", name: L10n.Present.undo) { [weak self] in self?.onUndo?() }, 4, right: true)
        place(ToolButton(symbol: "trash", name: L10n.Present.clear) { [weak self] in self?.onClear?() }, 5, right: true)
        place(ToolButton(symbol: "xmark", name: L10n.Present.done) { [weak self] in self?.onDone?() }, 6, right: true)
    }

    // MARK: Out of the notch and back

    /// Widens from `notch`, the closed notch on the screen, with a spring.
    func open(from notch: NSRect) {
        setShape(closedPath(notch))
        content.alphaValue = 0
        orderFrontRegardless()
        morph(to: NotchOutline.path(openRect, radius: radius, ear: ear), spring: true)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.25 * pace
            context.timingFunction = CAMediaTimingFunction(name: .easeIn)
            content.animator().alphaValue = 1
        }
    }

    /// Narrows into `notch`, the closed notch on the screen.
    func close(to notch: NSRect, completion: @escaping @MainActor () -> Void) {
        ignoresMouseEvents = true
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.15 * pace
            content.animator().alphaValue = 0
        }
        CATransaction.begin()
        CATransaction.setCompletionBlock { MainActor.assumeIsolated { completion() } }
        morph(to: closedPath(notch), spring: false)
        CATransaction.commit()
    }

    /// From the closed notch into a small half circle at its middle, which fades.
    func vanish() {
        CATransaction.begin()
        CATransaction.setCompletionBlock {
            MainActor.assumeIsolated {
                NSAnimationContext.runAnimationGroup({ context in
                    context.duration = 0.2 * self.pace
                    self.animator().alphaValue = 0
                }, completionHandler: { MainActor.assumeIsolated { self.orderOut(nil) } })
            }
        }
        let dot = NotchOutline.dot(midX: notchMiddle, top: openRect.maxY)
        morph(to: NotchOutline.path(dot, radius: dot.height, ear: ear), spring: false, duration: 0.2)
        CATransaction.commit()
    }

    private func closedPath(_ notch: NSRect) -> CGPath {
        let rect = NSRect(x: notch.minX - frame.minX, y: 0, width: notch.width, height: openRect.height)
        return NotchOutline.path(rect, radius: radius, ear: ear)
    }

    private func setShape(_ path: CGPath) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        shape.path = path
        toolsMask.path = path
        CATransaction.commit()
    }

    private func morph(to target: CGPath, spring: Bool, duration: CFTimeInterval = 0.24) {
        let animation: CABasicAnimation
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            animation = CABasicAnimation(keyPath: "path")
            animation.duration = 0.01
        } else if spring {
            let bounce = CASpringAnimation(keyPath: "path")
            bounce.stiffness = 260 / (pace * pace)
            bounce.damping = 22 / pace
            bounce.duration = bounce.settlingDuration
            animation = bounce
        } else {
            animation = CABasicAnimation(keyPath: "path")
            animation.duration = duration * pace
            animation.timingFunction = CAMediaTimingFunction(controlPoints: 0.4, 0, 0.2, 1)
        }
        // From where it is, should it be closed while still opening.
        animation.fromValue = shape.presentation()?.path ?? shape.path
        animation.toValue = target
        for layer in [shape, toolsMask] { layer.add(animation, forKey: "morph") }
        setShape(target)
    }

    func update(tool: PresentTool?, color: Int, effects on: Set<Effect>) {
        for (kind, button) in tools { button.isOn = kind == tool }
        for (index, button) in swatches.enumerated() { button.isOn = index == color }
        for (kind, button) in effects { button.isOn = on.contains(kind) }
    }
}

/// An icon or a colour in the toolbar: brighter under the pointer, on a light square
/// (a colour: ringed) while on.
@MainActor
private final class ToolButton: NSButton {
    private let onPress: () -> Void
    private var isSwatch = false
    private var hovers = false { didSet { restyle() } }
    var isOn = false {
        didSet {
            restyle()
            setAccessibilityValue(isOn ? 1 : 0)
        }
    }
    private let mark = CALayer()

    init(symbol: String, name: String, onPress: @escaping () -> Void) {
        self.onPress = onPress
        super.init(frame: .zero)
        image = NSImage(systemSymbolName: symbol, accessibilityDescription: name)?
            .withSymbolConfiguration(.init(pointSize: 13, weight: .medium))
        setUp(name)
    }

    init(swatch: NSColor, name: String, onPress: @escaping () -> Void) {
        self.onPress = onPress
        super.init(frame: .zero)
        isSwatch = true
        mark.backgroundColor = swatch.cgColor
        setUp(name)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    private func setUp(_ name: String) {
        title = ""
        imagePosition = .imageOnly
        isBordered = false
        toolTip = name
        setAccessibilityLabel(name)
        target = self
        action = #selector(pressed)
        wantsLayer = true
        mark.cornerRadius = 7
        mark.borderColor = NSColor.white.cgColor
        layer?.insertSublayer(mark, at: 0)
        restyle()
    }

    override func layout() {
        super.layout()
        mark.frame = bounds.insetBy(dx: isSwatch ? 8 : 2, dy: isSwatch ? 8 : 2)
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    @objc private func pressed() { onPress() }

    private func restyle() {
        if isSwatch {
            mark.borderWidth = isOn ? 2 : 0
            mark.opacity = isOn || hovers ? 1 : 0.7
        } else {
            mark.backgroundColor = NSColor.white.withAlphaComponent(isOn ? 0.25 : 0).cgColor
            contentTintColor = .white.withAlphaComponent(isOn || hovers ? 1 : 0.65)
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.activeAlways, .inVisibleRect, .mouseEnteredAndExited], owner: self))
    }

    override func mouseEntered(with event: NSEvent) { hovers = true }
    override func mouseExited(with event: NSEvent) { hovers = false }
}

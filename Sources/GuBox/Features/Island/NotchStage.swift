import AppKit
import GuBoxKit
import SwiftUI

/// Plays the notch's opening and closing in the small screen on the Notch page, with the
/// same shapes, light and timing as the real one (`IslandController`).
struct NotchStage: NSViewRepresentable {
    let island: IslandSettings
    let place: NotchPlace
    @Binding var isPlaying: Bool

    func makeNSView(context: Context) -> NotchStageView { NotchStageView() }

    func updateNSView(_ view: NotchStageView, context: Context) {
        if isPlaying, !view.isPlaying {
            view.play(island, at: place) { isPlaying = false }
        } else if !isPlaying, view.isPlaying {
            view.stop()
        }
    }
}

/// Everything in it has its real size in points; one transform makes it small.
final class NotchStageView: NSView {
    private(set) var isPlaying = false
    private var settings = IslandSettings()
    private var light: IslandLight?
    private let stage = CALayer()
    /// The panel, seen through its shape.
    private let panel = CALayer()
    private let shape = CAShapeLayer()
    /// The tabs' icons and what stands for a tab.
    private let content = CALayer()
    private var notch = NSRect.zero, full = NSRect.zero
    /// Grows with each run, so what is left of an earlier one does nothing.
    private var run = 0

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        stage.anchorPoint = .zero
        panel.mask = shape
        panel.addSublayer(content)
        stage.addSublayer(panel)
        stage.isHidden = true
        layer?.addSublayer(stage)
    }

    required init?(coder: NSCoder) { nil }

    /// The pointer drags the notch below it.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        if isPlaying { fit() }
    }

    /// The screen's top edge stays at the view's.
    private func fit() {
        guard stage.bounds.width > 0 else { return }
        let scale = bounds.width / stage.bounds.width
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        stage.transform = CATransform3DMakeScale(scale, scale, 1)
        stage.position = CGPoint(x: 0, y: bounds.height - stage.bounds.height * scale)
        CATransaction.commit()
    }

    // MARK: Playing

    func play(_ settings: IslandSettings, at place: NotchPlace, done: @escaping @MainActor () -> Void) {
        stop()
        isPlaying = true
        self.settings = settings
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        build(place)
        CATransaction.commit()
        fit()
        let id = run
        open(id)
        after(landing + 1.2 / pace, id) { [weak self] in
            self?.close(id) {
                self?.stop()
                done()
            }
        }
    }

    func stop() {
        run += 1
        isPlaying = false
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        stage.isHidden = true
        for layer in [panel, shape, content] { layer.removeAllAnimations() }
        light?.layer.removeFromSuperlayer()
        light = nil
        CATransaction.commit()
    }

    private func build(_ place: NotchPlace) {
        let screen = NSRect(origin: .zero, size: place.screenSize), size = place.panelSize(for: settings)
        stage.bounds = screen
        stage.isHidden = false
        panel.frame = screen
        panel.backgroundColor = settings.color.nsColor.cgColor
        panel.opacity = 1
        shape.frame = screen
        notch = NSRect(x: screen.midX + place.offset - place.size.width / 2, y: screen.maxY - place.size.height,
                       width: place.size.width, height: place.size.height)
        full = NSRect(x: notch.midX - size.width / 2, y: screen.maxY - size.height, width: size.width, height: size.height)
            .moved(into: NotchGeometry.room(beside: notch, on: screen))
        let light = IslandLight(settings: settings, frame: screen)
        stage.addSublayer(light.layer)
        self.light = light

        content.frame = full
        content.opacity = 0
        content.sublayers = nil
        // Drawn for the size they have here.
        let sharpness = (window?.backingScaleFactor ?? 2)
        let camera = place.offset == 0 ? nil : place.camera.map { screen.midX - $0 / 2 - full.minX...screen.midX + $0 / 2 - full.minX }
        let left = settings.kinds(in: .left), right = settings.kinds(in: .right)
        let icons = NotchGeometry.tabPlaces(left: left.count, right: right.count, width: full.width, camera: camera)
        for (kind, x) in zip(left + right, icons) {
            let icon = CALayer(), side = NotchGeometry.tabSize
            icon.frame = CGRect(x: x + 4, y: full.height - notch.height / 2 - side / 2 + 4, width: side - 8, height: side - 8)
            icon.contentsGravity = .resizeAspect
            icon.contentsScale = sharpness
            icon.contents = Self.white(kind.symbol)
            icon.opacity = 0.6
            content.addSublayer(icon)
        }
        for (index, part) in [0.42, 0.66, 0.54].enumerated() {
            let line = CALayer()
            let y = full.height - notch.height - 44 - CGFloat(index) * 34
            guard y > 24 else { break }
            line.frame = CGRect(x: 32, y: y, width: (full.width - 64) * part, height: 12)
            line.cornerRadius = 6
            line.backgroundColor = NSColor(white: 1, alpha: 0.16).cgColor
            content.addSublayer(line)
        }
    }

    private static func white(_ symbol: String) -> NSImage? {
        NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 24, weight: .regular).applying(.init(paletteColors: [.white])))
    }

    // MARK: Opening and closing, as in IslandController

    private var pace: Double { settings.animationPace }
    private var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    private var animation: IslandAnimation { reduceMotion ? .fade : settings.openAnimation }
    private var isLit: Bool { settings.lightEnabled && !reduceMotion }
    private var notchRadius: CGFloat { settings.bottomRadius }
    private var openRadius: CGFloat { max(settings.bottomRadius * 1.6, 14) }
    private var ear: CGFloat { settings.curvedTop ? IslandLight.ear : 0 }
    private var wide: NSRect { NSRect(x: full.minX, y: notch.minY, width: full.width, height: notch.height) }
    private var dot: NSRect { NotchOutline.dot(midX: notch.midX, top: notch.maxY) }
    private var startsAsDot: Bool { settings.zoomStart == .dot }
    private var seed: NSRect { startsAsDot ? dot : notch }
    private var seedRadius: CGFloat { startsAsDot ? dot.height : notchRadius }

    private var landing: TimeInterval {
        switch animation {
        case .grow: (isLit ? 0.35 : 0) + 0.16 + 0.4
        case .zoom: (isLit ? 0.35 : 0) + 0.4
        case .fade: 0.25
        }
    }

    private func open(_ id: Int) {
        light?.hide()
        fade(shape, to: isLit && animation != .fade ? 0 : 1, 0)
        switch animation {
        case .grow:
            setShape(notch, notchRadius)
            intro(notch, notchRadius, id) { [self] in
                light?.lightWholeEdge()
                if isLit { fade(shape, to: 1, 0.2) }
                morph(to: wide, notchRadius, 0.16, id) { [self] in
                    morph(to: full, openRadius, nil, id)
                    sweep(full, 0.5, id)
                    after(0.18, id) { [self] in fade(content, to: 1, 0.15) }
                }
            }
        case .zoom:
            setShape(seed, seedRadius)
            intro(seed, seedRadius, id) { [self] in
                light?.lightWholeEdge()
                if isLit { fade(shape, to: 1, 0.2) }
                morph(to: full, openRadius, nil, id)
                after(0.22, id) { [self] in fade(content, to: 1, 0.15) }
                after(NotchOutline.spring(pace: 1).settlingDuration, id) { [self] in light?.fade(to: 0, duration: 0.35) }
            }
        case .fade:
            setShape(full, openRadius)
            fade(panel, to: 0, 0)
            fade(panel, to: 1, 0.2)
            fade(content, to: 1, 0.2)
        }
    }

    private func close(_ id: Int, done: @escaping @MainActor () -> Void) {
        light?.place(full, radius: openRadius)
        fade(content, to: 0, 0.1)
        switch animation {
        case .grow:
            sweep(full, 0.22, reverse: true, id)
            morph(to: wide, notchRadius, 0.22, id) { [self] in
                if isLit { light?.lightWholeEdge() }
                morph(to: notch, notchRadius, 0.16, id) { [self] in leave(notch, notchRadius, id, done) }
            }
        case .zoom:
            sweep(full, 0.22, reverse: true, id)
            morph(to: seed, seedRadius, 0.24, id) { [self] in
                if isLit { light?.lightWholeEdge() }
                leave(seed, seedRadius, id, done)
            }
        case .fade:
            fade(panel, to: 0, 0.2, id, then: done)
        }
    }

    /// Back in the notch: the colour fades and the light goes back in, or without the light
    /// the shape draws in to a small half circle, which fades.
    private func leave(_ rect: NSRect, _ radius: CGFloat, _ id: Int, _ done: @escaping @MainActor () -> Void) {
        if isLit {
            fade(shape, to: 0, 0.18, id) { [self] in intro(rect, radius, reverse: true, id, then: done) }
        } else if animation == .zoom, startsAsDot {
            fade(shape, to: 0, 0.2, id, then: done)
        } else {
            morph(to: dot, dot.height, 0.2, id) { [self] in fade(shape, to: 0, 0.2, id, then: done) }
        }
    }

    // MARK: Steps

    private func path(_ rect: NSRect, _ radius: CGFloat) -> CGPath { NotchOutline.path(rect, radius: radius, ear: ear) }

    private func setShape(_ rect: NSRect, _ radius: CGFloat) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        shape.path = path(rect, radius)
        light?.place(rect, radius: radius)
        CATransaction.commit()
    }

    /// Moves the shape and the light to `rect`; with a spring when `duration` is nil.
    private func morph(to rect: NSRect, _ radius: CGFloat, _ duration: CFTimeInterval?, _ id: Int, then next: (@MainActor () -> Void)? = nil) {
        let animation: CABasicAnimation
        if let duration {
            animation = CABasicAnimation(keyPath: "path")
            animation.duration = duration * pace
            animation.timingFunction = CAMediaTimingFunction(controlPoints: 0.4, 0, 0.2, 1)
        } else {
            animation = NotchOutline.spring(pace: pace)
        }
        transaction(id, then: next) {
            for (layer, target) in [(shape, path(rect, radius))] + (light?.paths(for: rect, radius: radius) ?? []) {
                let step = animation.copy() as! CABasicAnimation
                step.fromValue = layer.presentation()?.path ?? layer.path
                step.toValue = target
                layer.path = target
                layer.add(step, forKey: "morph")
            }
        }
    }

    private func fade(_ layer: CALayer, to opacity: Float, _ duration: CFTimeInterval, _ id: Int? = nil, then next: (@MainActor () -> Void)? = nil) {
        transaction(id ?? run, then: next) {
            layer.removeAnimation(forKey: "fade")
            if duration > 0 {
                let step = CABasicAnimation(keyPath: "opacity")
                step.fromValue = layer.opacity
                step.toValue = opacity
                step.duration = duration * pace
                step.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                layer.add(step, forKey: "fade")
            }
            layer.opacity = opacity
        }
    }

    private func intro(_ rect: NSRect, _ radius: CGFloat, reverse: Bool = false, _ id: Int, then next: @escaping @MainActor () -> Void) {
        guard isLit, let light else { next(); return }
        light.intro(on: rect, radius: radius, reverse: reverse) { [weak self] in if self?.run == id { next() } }
    }

    private func sweep(_ rect: NSRect, _ duration: CFTimeInterval, reverse: Bool = false, _ id: Int) {
        guard isLit, let light else { return }
        light.sweep(on: rect, reverse: reverse, duration: duration) { [weak self] in
            guard !reverse else { return }
            self?.after(0.08, id) { self?.light?.fade(to: 0, duration: 0.35) }
        }
    }

    private func transaction(_ id: Int, then next: (@MainActor () -> Void)?, _ changes: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if let next {
            CATransaction.setCompletionBlock { MainActor.assumeIsolated { [weak self] in if self?.run == id { next() } } }
        }
        changes()
        CATransaction.commit()
    }

    private func after(_ seconds: TimeInterval, _ id: Int, _ work: @escaping @MainActor () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds * pace) { [weak self] in
            MainActor.assumeIsolated { if self?.run == id { work() } }
        }
    }
}

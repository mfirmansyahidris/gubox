import AppKit
import LookoutKit

enum PresentTool: CaseIterable {
    case pen, highlighter, arrow, box
}

/// The clear view over the whole screen: what is drawn, the zoomed picture of the screen
/// under it, the spotlight and the ring round the pointer. All of it is Core Animation
/// layers, so nothing is redrawn while nothing moves.
@MainActor
final class PresentCanvas: NSView {
    static let zoomScale: CGFloat = 2
    private static let spotRadius: CGFloat = 110
    private static let ringSize: CGFloat = 52

    /// Nil lets the pointer through to the apps below.
    var tool: PresentTool? = .pen
    var color: NSColor = .systemRed

    /// Holds what zooms: the picture of the screen and the ink on top of it.
    private let stage = CALayer()
    private let picture = CALayer()
    private let ink = CALayer()
    private let shade = CALayer()
    private let hole = CAShapeLayer()
    private let sides = (0..<4).map { _ in CALayer() }
    private let ring = CALayer()

    private var strokes: [CAShapeLayer] = []
    private var current: CAShapeLayer?
    private var path = CGMutablePath()
    private var start = CGPoint.zero
    private var moved = false

    private var scale: CGFloat = 1
    private var origin = CGPoint.zero

    init(frame: NSRect, backing: CGFloat) {
        super.init(frame: frame)
        wantsLayer = true
        // Not quite clear: a window's fully clear parts let clicks through.
        layer?.backgroundColor = NSColor.black.withAlphaComponent(0.01).cgColor
        for layer in [stage, picture, ink] {
            layer.anchorPoint = .zero
            layer.bounds = bounds
            layer.position = .zero
        }
        picture.contentsGravity = .resize
        picture.isHidden = true
        stage.addSublayer(picture)
        stage.addSublayer(ink)
        layer?.addSublayer(stage)

        let dark = NSColor.black.withAlphaComponent(0.65).cgColor
        let side = Self.spotRadius * 2
        hole.bounds = CGRect(x: 0, y: 0, width: side, height: side)
        let cut = CGMutablePath()
        cut.addRect(hole.bounds)
        cut.addEllipse(in: hole.bounds)
        hole.path = cut
        hole.fillRule = .evenOdd
        hole.fillColor = dark
        hole.contentsScale = backing
        shade.addSublayer(hole)
        for layer in sides {
            layer.backgroundColor = dark
            shade.addSublayer(layer)
        }
        shade.isHidden = true
        layer?.addSublayer(shade)

        ring.bounds = CGRect(x: 0, y: 0, width: Self.ringSize, height: Self.ringSize)
        ring.cornerRadius = Self.ringSize / 2
        ring.backgroundColor = NSColor.systemOrange.withAlphaComponent(0.3).cgColor
        ring.borderColor = NSColor.systemOrange.cgColor
        ring.borderWidth = 2
        ring.isHidden = true
        layer?.addSublayer(ring)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // MARK: Pointer effects

    var showsRing = false { didSet { quietly { ring.isHidden = !showsRing } } }
    var showsSpot = false { didSet { quietly { shade.isHidden = !showsSpot } } }

    /// Moves the ring, the spotlight and the zoomed area to the pointer.
    func follow(_ point: CGPoint) {
        quietly {
            if showsRing { ring.position = point }
            if showsSpot { placeSpot(at: point) }
            // Held still while a stroke is drawn, or the picture would run from the pen.
            if scale > 1, current == nil { setZoom(scale, at: point) }
        }
    }

    /// The square with the round hole, and the rest of the screen in four plain pieces.
    private func placeSpot(at point: CGPoint) {
        let r = Self.spotRadius
        let box = CGRect(x: point.x.rounded() - r, y: point.y.rounded() - r, width: 2 * r, height: 2 * r)
        hole.position = CGPoint(x: box.midX, y: box.midY)
        let w = bounds.width, h = bounds.height
        let low = max(0, box.minY), high = min(h, box.maxY)
        sides[0].frame = CGRect(x: 0, y: high, width: w, height: max(0, h - high))
        sides[1].frame = CGRect(x: 0, y: 0, width: w, height: low)
        sides[2].frame = CGRect(x: 0, y: low, width: max(0, box.minX), height: high - low)
        sides[3].frame = CGRect(x: box.maxX, y: low, width: max(0, w - box.maxX), height: high - low)
    }

    // MARK: Zoom

    var isZoomed: Bool { scale > 1 }

    /// A new picture of the screen; the first one starts the zoom.
    func show(_ surface: IOSurface, at point: CGPoint) {
        quietly {
            picture.contents = surface
            picture.isHidden = false
        }
        if !isZoomed { animate { setZoom(Self.zoomScale, at: point) } }
    }

    func endZoom() {
        guard isZoomed else { return }
        animate {
            CATransaction.setCompletionBlock { [weak self] in
                MainActor.assumeIsolated {
                    guard let self, !self.isZoomed else { return }
                    self.quietly {
                        self.picture.isHidden = true
                        self.picture.contents = nil
                    }
                }
            }
            setZoom(1, at: origin)
        }
    }

    /// Scaled round `point`, which stays where it is: a click there lands on the same
    /// spot of the app below.
    private func setZoom(_ scale: CGFloat, at point: CGPoint) {
        self.scale = scale
        origin = point
        stage.setAffineTransform(CGAffineTransform(a: scale, b: 0, c: 0, d: scale,
                                                   tx: (1 - scale) * point.x, ty: (1 - scale) * point.y))
    }

    /// A point on screen, in the ink's unzoomed coordinates.
    private func inkPoint(_ event: NSEvent) -> CGPoint {
        let point = convert(event.locationInWindow, from: nil)
        return CGPoint(x: (point.x - (1 - scale) * origin.x) / scale, y: (point.y - (1 - scale) * origin.y) / scale)
    }

    // MARK: Drawing

    override func mouseDown(with event: NSEvent) {
        guard let tool else { return }
        start = inkPoint(event)
        moved = false
        path = CGMutablePath()
        path.move(to: start)
        let stroke = CAShapeLayer()
        stroke.frame = ink.bounds
        stroke.contentsScale = (window?.backingScaleFactor ?? 2) * scale
        stroke.strokeColor = color.cgColor
        stroke.fillColor = nil
        stroke.lineCap = .round
        stroke.lineJoin = .round
        // As thick on screen when drawn zoomed in.
        stroke.lineWidth = (tool == .highlighter ? 22 : 4) / scale
        stroke.opacity = tool == .highlighter ? 0.35 : 1
        quietly { ink.addSublayer(stroke) }
        current = stroke
    }

    override func mouseDragged(with event: NSEvent) {
        guard let tool, let current else { return }
        let point = inkPoint(event)
        moved = true
        switch tool {
        case .pen, .highlighter:
            path.addLine(to: point)
        case .box:
            path = CGMutablePath()
            path.addRect(CGRect(x: min(start.x, point.x), y: min(start.y, point.y),
                                width: abs(point.x - start.x), height: abs(point.y - start.y)))
        case .arrow:
            path = CGMutablePath()
            path.move(to: start)
            path.addLine(to: point)
            let angle = atan2(point.y - start.y, point.x - start.x), length = 18 / scale
            for turn in [-0.5, 0.5] {
                path.move(to: point)
                path.addLine(to: CGPoint(x: point.x - length * cos(angle + turn), y: point.y - length * sin(angle + turn)))
            }
        }
        quietly { current.path = path.copy() }
    }

    override func mouseUp(with event: NSEvent) {
        guard let current else { return }
        self.current = nil
        if moved { strokes.append(current) } else { current.removeFromSuperlayer() }
        // The zoomed area catches up with the pointer.
        if isZoomed { animate { setZoom(scale, at: convert(event.locationInWindow, from: nil)) } }
    }

    func undo() { quietly { strokes.popLast()?.removeFromSuperlayer() } }

    /// Something is drawn, or being drawn.
    var hasInk: Bool { !strokes.isEmpty || current != nil }

    func clear() {
        quietly {
            strokes.forEach { $0.removeFromSuperlayer() }
            current?.removeFromSuperlayer()
        }
        strokes = []
        current = nil
    }

    // MARK: Transactions

    private func quietly(_ work: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        work()
        CATransaction.commit()
    }

    private func animate(_ work: () -> Void) {
        CATransaction.begin()
        CATransaction.setAnimationDuration(NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 0.2)
        work()
        CATransaction.commit()
    }
}

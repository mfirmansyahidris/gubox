import AppKit
import LookoutKit

/// The light along the island's edge while it opens and closes.
///
/// A gradient layer gives the colour (one colour twice, or a rainbow); the lines that
/// make up the effect are its mask, so every style and colour share one code path. Paths
/// are in the island's coordinates (origin bottom left, the top edge at the screen's top)
/// and sit just outside the island, so around the notch they show beside the camera.
@MainActor
final class IslandLight {
    let layer = CAGradientLayer()
    private let mask = CALayer()
    private let style: IslandLightStyle
    /// Each line and how it follows the island's shape.
    private var lines: [(layer: CAShapeLayer, path: (NSRect, CGFloat) -> CGPath)] = []

    init(settings: IslandSettings, frame: NSRect) {
        style = settings.lightStyle
        layer.frame = frame
        layer.opacity = 0
        layer.startPoint = CGPoint(x: 0, y: 0.5)
        layer.endPoint = CGPoint(x: 1, y: 0.5)
        layer.colors = Self.colors(for: settings)
        mask.frame = layer.bounds
        layer.mask = mask

        let builders: [(NSRect, CGFloat) -> CGPath] = switch style {
        case .split: [{ Self.half($0, $1, side: -1) }, { Self.half($0, $1, side: 1) }]
        case .orbit, .shimmer: [{ Self.outline($0, $1) }]
        case .bottom: [{ Self.bottom($0, $1) }]
        }
        let alpha: CGFloat = settings.lightColor == .white ? 0.6 : 0.9
        for build in builders {
            let line = CAShapeLayer()
            line.frame = mask.bounds
            line.fillColor = nil
            line.strokeColor = NSColor.white.withAlphaComponent(alpha).cgColor
            line.lineWidth = settings.lightWidth
            line.lineCap = .butt
            line.shadowColor = NSColor.white.cgColor
            line.shadowOpacity = 0.35
            line.shadowRadius = 1.5
            line.shadowOffset = .zero
            mask.addSublayer(line)
            lines.append((line, build))
        }
    }

    private static func colors(for settings: IslandSettings) -> [CGColor] {
        switch settings.lightColor {
        case .white:
            return [NSColor.white.cgColor, NSColor.white.cgColor]
        case .custom:
            let color = settings.lightCustomColor.nsColor.cgColor
            return [color, color]
        case .rainbow:
            return [
                NSColor(srgbRed: 0.36, green: 0.79, blue: 0.65, alpha: 1),
                NSColor(srgbRed: 0.52, green: 0.72, blue: 0.92, alpha: 1),
                NSColor(srgbRed: 0.69, green: 0.66, blue: 0.93, alpha: 1),
                NSColor(srgbRed: 0.94, green: 0.60, blue: 0.48, alpha: 1)
            ].map(\.cgColor)
        }
    }

    /// The paths for the island at `rect`, for animating alongside its shape.
    func paths(for rect: NSRect, radius: CGFloat) -> [(CAShapeLayer, CGPath)] {
        lines.map { ($0.layer, $0.path(rect, radius)) }
    }

    /// Puts the lines on `rect` at once, without the intro.
    func place(_ rect: NSRect, radius: CGFloat) {
        for (line, path) in paths(for: rect, radius: radius) {
            line.removeAllAnimations()
            line.path = path
            line.strokeStart = 0
            line.strokeEnd = 1
            line.lineDashPattern = nil
        }
    }

    /// The first moment of opening: the light appears on `rect` (the notch, or the whole
    /// island for animations that do not grow). `reverse` plays it backwards, for closing.
    func intro(on rect: NSRect, radius: CGFloat, reverse: Bool = false, completion: @escaping @MainActor () -> Void) {
        place(rect, radius: radius)
        layer.removeAnimation(forKey: "fade")
        layer.opacity = 1
        let duration: CFTimeInterval = 0.35
        CATransaction.begin()
        CATransaction.setCompletionBlock { MainActor.assumeIsolated { completion() } }
        for (line, _) in lines {
            switch style {
            case .split:
                animate(line, "strokeEnd", from: reverse ? 1 : 0, to: reverse ? 0 : 1, duration: duration)
            case .bottom:
                animate(line, "strokeStart", from: reverse ? 0 : 0.5, to: reverse ? 0.5 : 0, duration: duration)
                animate(line, "strokeEnd", from: reverse ? 1 : 0.5, to: reverse ? 0.5 : 1, duration: duration)
            case .orbit:
                // A short dash runs once along the outline, then the whole edge lights.
                let length = Self.length(rect)
                line.lineDashPattern = [NSNumber(value: Double(length * 0.3)), NSNumber(value: Double(length * 2))]
                animate(line, "lineDashPhase", from: reverse ? 0 : length * 1.3, to: reverse ? length * 1.3 : 0, duration: duration)
            case .shimmer:
                startShimmer(line, length: Self.length(rect))
            }
        }
        CATransaction.commit()
    }

    /// After the intro, the edge is lit along its whole length while the island moves.
    func lightWholeEdge() {
        guard style != .shimmer else { return }
        for (line, _) in lines {
            line.lineDashPattern = nil
            line.strokeStart = 0
            line.strokeEnd = 1
        }
    }

    func fade(to opacity: Float, duration: CFTimeInterval) {
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = layer.presentation()?.opacity ?? layer.opacity
        fade.toValue = opacity
        fade.duration = duration
        layer.opacity = opacity
        layer.add(fade, forKey: "fade")
    }

    func hide() {
        layer.removeAllAnimations()
        layer.opacity = 0
        lines.forEach { $0.layer.removeAllAnimations() }
    }

    private func animate(_ line: CAShapeLayer, _ keyPath: String, from: CGFloat, to: CGFloat, duration: CFTimeInterval) {
        let animation = CABasicAnimation(keyPath: keyPath)
        animation.fromValue = from
        animation.toValue = to
        animation.duration = duration
        animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        line.setValue(to, forKeyPath: keyPath)
        line.add(animation, forKey: keyPath)
    }

    private func startShimmer(_ line: CAShapeLayer, length: CGFloat) {
        let full = max(length, 600)
        line.lineDashPattern = [NSNumber(value: Double(full * 0.25)), NSNumber(value: Double(full * 0.75))]
        let run = CABasicAnimation(keyPath: "lineDashPhase")
        run.fromValue = full
        run.toValue = 0
        run.duration = 1.1
        run.repeatCount = .infinity
        line.add(run, forKey: "shimmer")
    }

    // MARK: Paths

    private static let outset: CGFloat = 1

    /// The island's edge from the top left, down, along the bottom and up to the top right.
    static func outline(_ island: NSRect, _ radius: CGFloat) -> CGPath {
        let rect = island.insetBy(dx: -outset, dy: -outset)
        let r = cornerRadius(rect, radius)
        let path = CGMutablePath()
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + r))
        path.addArc(tangent1End: CGPoint(x: rect.minX, y: rect.minY), tangent2End: CGPoint(x: rect.minX + r, y: rect.minY), radius: r)
        path.addLine(to: CGPoint(x: rect.maxX - r, y: rect.minY))
        path.addArc(tangent1End: CGPoint(x: rect.maxX, y: rect.minY), tangent2End: CGPoint(x: rect.maxX, y: rect.minY + r), radius: r)
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        return path
    }

    /// One side's half: from the bottom centre out to the side and up. `side` -1 left, 1 right.
    static func half(_ island: NSRect, _ radius: CGFloat, side: CGFloat) -> CGPath {
        let rect = island.insetBy(dx: -outset, dy: -outset)
        let r = cornerRadius(rect, radius)
        let edge = side < 0 ? rect.minX : rect.maxX
        let path = CGMutablePath()
        path.move(to: CGPoint(x: rect.midX, y: rect.minY))
        path.addLine(to: CGPoint(x: edge - side * r, y: rect.minY))
        path.addArc(tangent1End: CGPoint(x: edge, y: rect.minY), tangent2End: CGPoint(x: edge, y: rect.minY + r), radius: r)
        path.addLine(to: CGPoint(x: edge, y: rect.maxY))
        return path
    }

    /// The straight part of the bottom edge.
    static func bottom(_ island: NSRect, _ radius: CGFloat) -> CGPath {
        let rect = island.insetBy(dx: -outset, dy: -outset)
        let r = cornerRadius(rect, radius)
        let path = CGMutablePath()
        path.move(to: CGPoint(x: rect.minX + r, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - r, y: rect.minY))
        return path
    }

    private static func cornerRadius(_ rect: NSRect, _ radius: CGFloat) -> CGFloat {
        min(radius + outset, rect.height / 2, rect.width / 2)
    }

    private static func length(_ rect: NSRect) -> CGFloat {
        2 * rect.height + rect.width + 8
    }
}

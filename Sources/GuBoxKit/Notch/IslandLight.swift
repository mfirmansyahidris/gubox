import AppKit

/// The light along the island's edge while it opens and closes.
///
/// A gradient layer gives the colour (one colour twice, or a rainbow); the lines that
/// make up the effect are its mask, so every style and colour share one code path. Paths
/// are in the island's coordinates (origin bottom left, the top edge at the screen's top)
/// and sit just outside the island, so around the notch they show beside the camera.
@MainActor
public final class IslandLight {
    public let layer = CAGradientLayer()
    private let mask = CALayer()
    private let style: IslandLightStyle
    /// Every duration is multiplied by this (the animation duration setting).
    private let pace: Double
    /// One line of the light and how it follows the island's shape.
    private struct Line {
        let layer: CAShapeLayer
        let path: (NSRect, CGFloat) -> CGPath
        /// Shimmer's bright glint, which slides over its dim edge.
        let isGlint: Bool
    }
    private var lines: [Line] = []

    /// Room around the island inside the layer, so the lines just outside its edge (and
    /// their glow) are drawn: a layer draws nothing beyond its bounds.
    /// Wide enough for the island's spring going past its size too.
    private static let pad: CGFloat = 36
    /// The curved top corners' size, as the island's own shape has them.
    public static let ear: CGFloat = 10

    /// The curved top corner for a shape `height` tall with bottom corners of `radius`:
    /// smaller on a shape too short for it, so it never meets the bottom corner.
    public static func earSize(_ ear: CGFloat, height: CGFloat, radius: CGFloat) -> CGFloat {
        min(ear, max(0, height - radius) / 2)
    }
    /// Shimmer's dim edge, against the full light.
    private static let dimEdge: Float = 0.3

    public init(settings: IslandSettings, frame: NSRect) {
        style = settings.lightStyle
        let ear = settings.curvedTop ? IslandLight.ear : 0
        pace = settings.animationPace
        layer.frame = frame.insetBy(dx: -Self.pad, dy: -Self.pad)
        layer.opacity = 0
        layer.startPoint = CGPoint(x: 0, y: 0.5)
        layer.endPoint = CGPoint(x: 1, y: 0.5)
        layer.colors = Self.colors(for: settings)
        mask.frame = layer.bounds
        layer.mask = mask

        let halves: [(NSRect, CGFloat) -> CGPath] = [
            { Self.half($0, $1, side: -1, ear: ear) }, { Self.half($0, $1, side: 1, ear: ear) }
        ]
        let builders: [(path: (NSRect, CGFloat) -> CGPath, isGlint: Bool)] = switch style {
        case .split, .orbit: halves.map { ($0, false) }
        case .shimmer: halves.map { ($0, false) } + halves.map { ($0, true) }
        case .bottom: [({ Self.bottom($0, $1) }, false)]
        }
        let alpha: CGFloat = settings.lightColor == .white ? 0.6 : 0.9
        for (raw, isGlint) in builders {
            // Paths are worked out in the island's coordinates, then moved into the layer's.
            let build: (NSRect, CGFloat) -> CGPath = { rect, radius in
                var shift = CGAffineTransform(translationX: Self.pad, y: Self.pad)
                return raw(rect, radius).copy(using: &shift) ?? raw(rect, radius)
            }
            let line = CAShapeLayer()
            line.frame = mask.bounds
            line.fillColor = nil
            line.strokeColor = NSColor.white.withAlphaComponent(isGlint ? 1 : alpha).cgColor
            line.lineWidth = settings.lightWidth * (isGlint ? 1.6 : 1)
            line.lineCap = isGlint ? .round : .butt
            line.shadowColor = NSColor.white.cgColor
            line.shadowOpacity = isGlint ? 0.9 : 0.35
            line.shadowRadius = isGlint ? 3 : 1.5
            line.shadowOffset = .zero
            mask.addSublayer(line)
            lines.append(Line(layer: line, path: build, isGlint: isGlint))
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
    public func paths(for rect: NSRect, radius: CGFloat) -> [(CAShapeLayer, CGPath)] {
        lines.map { ($0.layer, $0.path(rect, radius)) }
    }

    /// Puts the lines on `rect` at once, without the intro.
    public func place(_ rect: NSRect, radius: CGFloat) {
        for line in lines {
            line.layer.removeAllAnimations()
            line.layer.path = line.path(rect, radius)
            line.layer.strokeStart = 0
            line.layer.strokeEnd = 1
            line.layer.lineDashPattern = nil
            line.layer.opacity = 1
        }
    }

    /// The light on the notch (or on the hint). `reverse` plays it backwards, for closing.
    /// - split, bottom: it grows from below the camera out to both sides and up.
    /// - orbit: a dash on each side runs up from below the camera and rests at the top.
    /// - shimmer: the glint slides down once to the bottom centre over a dim edge.
    public func intro(on rect: NSRect, radius: CGFloat, reverse: Bool = false, completion: @escaping @MainActor () -> Void) {
        place(rect, radius: radius)
        layer.removeAnimation(forKey: "fade")
        layer.opacity = 1
        let duration: CFTimeInterval = 0.35
        CATransaction.begin()
        CATransaction.setCompletionBlock { MainActor.assumeIsolated { completion() } }
        for line in lines {
            let layer = line.layer
            switch style {
            case .split:
                // Each half runs from the top down to the bottom centre: moving its start
                // back from the end spreads the light out from below the camera.
                animate(layer, "strokeStart", from: reverse ? 0 : 1, to: reverse ? 1 : 0, duration: duration)
            case .bottom:
                animate(layer, "strokeStart", from: reverse ? 0 : 0.5, to: reverse ? 0.5 : 0, duration: duration)
                animate(layer, "strokeEnd", from: reverse ? 1 : 0.5, to: reverse ? 0.5 : 1, duration: duration)
            case .orbit:
                let (length, dash) = dash(on: rect)
                layer.lineDashPattern = [NSNumber(value: Double(dash)), NSNumber(value: Double(length * 2))]
                animate(layer, "lineDashPhase", from: reverse ? 0 : dash - length, to: reverse ? dash - length : 0,
                        duration: duration)
            case .shimmer:
                if line.isGlint {
                    let (length, dash) = dash(on: rect)
                    layer.lineDashPattern = [NSNumber(value: Double(dash)), NSNumber(value: Double(length * 2))]
                    animate(layer, "lineDashPhase", from: reverse ? dash - length : dash,
                            to: reverse ? dash : dash - length, duration: duration * 1.2)
                } else {
                    animate(layer, "opacity", from: reverse ? CGFloat(Self.dimEdge) : 0,
                            to: reverse ? 0 : CGFloat(Self.dimEdge), duration: duration)
                }
            }
        }
        CATransaction.commit()
    }

    /// The light on the open island: down the left and right edges, along the bottom,
    /// stopping at the bottom centre. Run it while the shape moves to `rect` (the paths
    /// animate with the shape). `reverse` runs it back up, for closing.
    /// - split: both sides fill in from the top to the bottom centre.
    /// - orbit: a dash on each side runs down and meets the other at the bottom centre.
    /// - shimmer: the edge lights dimly and a bright glint slides down to the bottom centre.
    /// - bottom: the bottom edge draws in from both corners to the centre.
    public func sweep(on rect: NSRect, reverse: Bool = false, duration: CFTimeInterval,
               completion: (@MainActor () -> Void)? = nil) {
        layer.removeAnimation(forKey: "fade")
        layer.opacity = 1
        CATransaction.begin()
        CATransaction.setCompletionBlock { MainActor.assumeIsolated { completion?() } }
        for line in lines {
            let layer = line.layer
            Self.stopAll(but: "morph", on: layer)
            layer.strokeStart = 0
            layer.strokeEnd = 1
            switch style {
            case .split:
                layer.lineDashPattern = nil
                animate(layer, "strokeEnd", from: reverse ? 1 : 0, to: reverse ? 0 : 1, duration: duration)
            case .orbit:
                // The dash enters at the top and ends exactly at the bottom centre.
                let (length, dash) = dash(on: rect)
                layer.lineDashPattern = [NSNumber(value: Double(dash)), NSNumber(value: Double(length * 2))]
                animate(layer, "lineDashPhase", from: reverse ? dash - length : dash,
                        to: reverse ? dash : dash - length, duration: duration)
            case .shimmer:
                if line.isGlint {
                    let (length, dash) = dash(on: rect)
                    layer.lineDashPattern = [NSNumber(value: Double(dash)), NSNumber(value: Double(length * 2))]
                    animate(layer, "lineDashPhase", from: reverse ? dash - length : dash,
                            to: reverse ? dash : dash - length, duration: duration * 1.2)
                } else {
                    layer.lineDashPattern = nil
                    animate(layer, "opacity", from: reverse ? CGFloat(Self.dimEdge) : 0,
                            to: reverse ? 0 : CGFloat(Self.dimEdge), duration: duration * 0.4)
                }
            case .bottom:
                layer.lineDashPattern = nil
                animate(layer, "strokeStart", from: reverse ? 0.5 : 0, to: reverse ? 0 : 0.5, duration: duration)
                animate(layer, "strokeEnd", from: reverse ? 0.5 : 1, to: reverse ? 1 : 0.5, duration: duration)
            }
        }
        CATransaction.commit()
    }

    /// The light held still: the hint while the pointer stays, or the moment between the
    /// notch and the island. Nothing keeps running. Split and bottom light the whole
    /// edge, shimmer its dim edge alone, and orbit's dashes stay where they are.
    public func lightWholeEdge() {
        for line in lines {
            let layer = line.layer
            if style == .orbit {
                if let phase = layer.presentation()?.lineDashPhase { layer.lineDashPhase = phase }
                Self.stopAll(but: "morph", on: layer)
                continue
            }
            Self.stopAll(but: "morph", on: layer)
            layer.lineDashPattern = nil
            layer.strokeStart = 0
            layer.strokeEnd = 1
            if style == .shimmer {
                layer.opacity = line.isGlint ? 0 : Self.dimEdge
            }
        }
    }

    /// Orbit's and shimmer's dash on a half of `rect`: the half's length, a little long,
    /// and the dash's.
    private func dash(on rect: NSRect) -> (length: CGFloat, dash: CGFloat) {
        let length = rect.height + rect.width / 2
        return (length, min(length * (style == .orbit ? 0.35 : 0.14), style == .orbit ? 400 : 90))
    }

    public func fade(to opacity: Float, duration: CFTimeInterval) {
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = layer.presentation()?.opacity ?? layer.opacity
        fade.toValue = opacity
        fade.duration = duration * pace
        layer.opacity = opacity
        layer.add(fade, forKey: "fade")
    }

    public func hide() {
        layer.removeAllAnimations()
        layer.opacity = 0
        for line in lines {
            line.layer.removeAllAnimations()
            line.layer.lineDashPattern = nil
        }
    }

    /// Stops a line's animations except `key`: the island's shape growing ("morph") keeps
    /// carrying the line while the light runs along it.
    private static func stopAll(but key: String, on layer: CALayer) {
        for other in layer.animationKeys() ?? [] where other != key {
            layer.removeAnimation(forKey: other)
        }
    }

    private func animate(_ line: CAShapeLayer, _ keyPath: String, from: CGFloat, to: CGFloat, duration: CFTimeInterval) {
        let animation = CABasicAnimation(keyPath: keyPath)
        animation.fromValue = from
        animation.toValue = to
        animation.duration = duration * pace
        animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        line.setValue(to, forKeyPath: keyPath)
        line.add(animation, forKey: keyPath)
    }

    // MARK: Paths

    private static let outset: CGFloat = 1

    /// One side's half: from the top of the side down, round the corner and along the
    /// bottom to the bottom centre. `side` -1 left, 1 right.
    static func half(_ island: NSRect, _ radius: CGFloat, side: CGFloat, ear: CGFloat = 0) -> CGPath {
        let rect = island.insetBy(dx: -outset, dy: -outset)
        let r = cornerRadius(rect, radius)
        let edge = side < 0 ? rect.minX : rect.maxX
        let e = earSize(ear, height: island.height, radius: min(radius, island.height, island.width / 2))
        let path = CGMutablePath()
        // From the screen's edge, round the curved top corner (none when `ear` is 0).
        path.move(to: CGPoint(x: edge + side * e, y: island.maxY))
        path.addQuadCurve(to: CGPoint(x: edge, y: island.maxY - e), control: CGPoint(x: edge, y: island.maxY))
        path.addLine(to: CGPoint(x: edge, y: rect.minY + r))
        path.addArc(tangent1End: CGPoint(x: edge, y: rect.minY), tangent2End: CGPoint(x: edge - side * r, y: rect.minY), radius: r)
        path.addLine(to: CGPoint(x: rect.midX, y: rect.minY))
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
        min(radius + outset, rect.height, rect.width / 2)
    }
}

import AppKit

/// The outline alerts and the presentation tools share with the island: rounded bottom
/// corners, and top corners that curve out into the screen edge when `ear` is not 0.
/// Always the same elements whatever the size, so shapes morph into each other.
@MainActor
public enum NotchOutline {
    /// A small half circle hanging from the top edge: Zoom can start from it, and closing
    /// ends in it. Its radius is its height.
    public static func dot(midX: CGFloat, top: CGFloat) -> NSRect {
        let radius: CGFloat = 12
        return NSRect(x: midX - radius, y: top - radius, width: 2 * radius, height: radius)
    }

    /// The spring the panel lands with; slower or faster by `pace`, with the same bounce.
    public static func spring(pace: Double) -> CASpringAnimation {
        let spring = CASpringAnimation(keyPath: "path")
        spring.stiffness = 260 / (pace * pace)
        spring.damping = 22 / pace
        spring.duration = spring.settlingDuration
        return spring
    }

    public static func path(_ rect: NSRect, radius: CGFloat, ear: CGFloat) -> CGPath {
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
}

import AppKit

/// The camera housing at the top of the screen, which the island grows out of.
public enum NotchGeometry {
    /// The screen with a notch (the built-in display), or the main screen.
    @MainActor
    public static var screen: NSScreen? {
        NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.main
    }

    /// The notch's size on `screen`, or nil when it has none.
    @MainActor
    public static func detectedSize(on screen: NSScreen? = screen) -> NSSize? {
        guard let screen,
              let left = screen.auxiliaryTopLeftArea,
              let right = screen.auxiliaryTopRightArea else { return nil }
        return NSSize(width: right.minX - left.maxX, height: screen.safeAreaInsets.top)
    }

    /// Used on screens without a notch: a band in the middle of the menu bar.
    @MainActor
    public static func fallbackSize(on screen: NSScreen? = screen) -> NSSize {
        let barHeight = screen.map { $0.frame.maxY - $0.visibleFrame.maxY } ?? 24
        return NSSize(width: 200, height: max(barHeight, 24))
    }

    /// The size the island uses: the user's values where set, this Mac's notch otherwise.
    @MainActor
    public static func size(for settings: IslandSettings, on screen: NSScreen? = screen) -> NSSize {
        let base = detectedSize(on: screen) ?? fallbackSize(on: screen)
        return NSSize(width: settings.notchWidth ?? base.width, height: settings.notchHeight ?? base.height)
    }

    /// The notch's rectangle in screen coordinates, at the top of `screen`: in the middle, or
    /// where the user put it.
    @MainActor
    public static func frame(for settings: IslandSettings, on screen: NSScreen) -> NSRect {
        let size = size(for: settings, on: screen)
        let offset = offset(for: settings.position, width: size.width, camera: detectedSize(on: screen)?.width, screen: screen.frame.width)
        return NSRect(
            x: screen.frame.midX + offset - size.width / 2,
            y: screen.frame.maxY - size.height,
            width: size.width,
            height: size.height
        )
    }

    // MARK: The open panel

    /// Room round the panel in its window, for the light and the spring.
    public static let panelMargin: CGFloat = 40
    /// Between the notch's row and the tab, and below the tab.
    public static let panelGap: CGFloat = 8, panelBottom: CGFloat = 14

    /// The open panel with its notch's row: as set, kept on the screen and wider than the notch
    /// with its icons.
    public static func panelSize(for settings: IslandSettings, notch: CGSize, screen: CGSize) -> CGSize {
        let content = settings.visibleTabs.isEmpty ? 24 : min(settings.windowHeight, screen.height * 0.8)
        return CGSize(width: min(max(settings.windowWidth, notch.width + 160), screen.width - 2 * panelMargin - 8),
                      height: notch.height + panelGap + content + panelBottom)
    }

    /// A tab's icon in the notch's row.
    public static let tabSize: CGFloat = 24

    /// Where the tabs' icons start in a row `width` wide, from the left: the left ones sit packed
    /// against the left edge, the right ones against the right edge, all clear of `camera` (nil
    /// when the notch is at the camera).
    public static func tabPlaces(left: Int, right: Int, width: CGFloat, camera: ClosedRange<CGFloat>?) -> [CGFloat] {
        // Clear of the rounded corners.
        let edge: CGFloat = 18, gap: CGFloat = 10
        let hidden = camera.map { $0.lowerBound - gap - tabSize...$0.upperBound + gap }
        var x = edge
        let lefts = (0..<left).map { _ in
            if let hidden, hidden.contains(x) { x = hidden.upperBound }
            defer { x += tabSize + gap }
            return x
        }
        x = width - edge - tabSize
        let rights = (0..<right).map { _ in
            if let hidden, hidden.contains(x) { x = hidden.lowerBound }
            defer { x -= tabSize + gap }
            return x
        }
        return lefts + rights.reversed()
    }

    // MARK: Away from the middle

    /// Kept free beside the notch, for its curved corners.
    public static let side: CGFloat = 12

    /// The furthest the notch goes from the middle.
    public static func furthest(width: CGFloat, screen: CGFloat) -> CGFloat {
        max(0, ((screen - width) / 2 - side).rounded(.down))
    }

    /// How far from the middle the notch is for `position`. It never covers a part of the
    /// camera: near it, the notch goes back to the middle or clear of the camera.
    public static func offset(for position: Double, width: CGFloat, camera: CGFloat?, screen: CGFloat) -> CGFloat {
        let furthest = furthest(width: width, screen: screen)
        let wanted = (furthest * position).rounded()
        guard let camera else { return wanted }
        let clear = (camera + width) / 2 + side
        guard clear <= furthest, abs(wanted) >= clear / 2 else { return 0 }
        return wanted < 0 ? min(wanted, -clear) : max(wanted, clear)
    }

    /// The camera's own rectangle on `screen`, or nil when it has none.
    @MainActor
    public static func camera(on screen: NSScreen) -> NSRect? {
        detectedSize(on: screen).map {
            NSRect(x: screen.frame.midX - $0.width / 2, y: screen.frame.maxY - $0.height, width: $0.width, height: $0.height)
        }
    }

    /// The camera, when the notch was moved away from it: what shows in its row has to stay
    /// clear of it.
    @MainActor
    public static func cameraLeft(by notch: NSRect, on screen: NSScreen) -> NSRect? {
        camera(on: screen).flatMap { abs($0.midX - notch.midX) < 1 ? nil : $0 }
    }

    /// Where what grows out of `notch` can be, from left to right: on the screen, and beside
    /// the camera with `avoiding`.
    public static func room(beside notch: NSRect, on screen: NSRect, avoiding camera: NSRect? = nil) -> ClosedRange<CGFloat> {
        var low = screen.minX + side, high = screen.maxX - side
        if let camera {
            if notch.midX < camera.midX { high = camera.minX - side } else { low = camera.maxX + side }
        }
        return low...max(low, high)
    }
}

extension NSRect {
    /// Moved sideways, no further than needed, until all of it is in `room`.
    public func moved(into room: ClosedRange<CGFloat>) -> NSRect {
        var rect = self
        rect.origin.x = max(min(minX, room.upperBound - width), room.lowerBound)
        return rect
    }
}

extension HexColor {
    public var nsColor: NSColor {
        NSColor(srgbRed: red, green: green, blue: blue, alpha: 1)
    }
}

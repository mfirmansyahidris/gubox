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

    /// The notch's rectangle in screen coordinates, centred at the top of `screen`.
    @MainActor
    public static func frame(for settings: IslandSettings, on screen: NSScreen) -> NSRect {
        let size = size(for: settings, on: screen)
        return NSRect(
            x: screen.frame.midX - size.width / 2,
            y: screen.frame.maxY - size.height,
            width: size.width,
            height: size.height
        )
    }
}

extension HexColor {
    public var nsColor: NSColor {
        NSColor(srgbRed: red, green: green, blue: blue, alpha: 1)
    }
}

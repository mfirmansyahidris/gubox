import AppKit

/// App colors as AppKit colors. Each has a light and a dark value and resolves
/// against the appearance it is drawn in, so the same color works in SwiftUI
/// views and in images drawn for the menu bar.
public enum PaletteColor {
    public static let cpu = NSColor(light: 0x185FA5, dark: 0x85B7EB)
    public static let cpuSystem = NSColor(light: 0xD85A30, dark: 0xF0997B)
    public static let memory = NSColor(light: 0x534AB7, dark: 0xAFA9EC)
    public static let memoryWired = NSColor(light: 0xD4537E, dark: 0xED93B1)
    public static let memoryCompressed = NSColor(light: 0xBA7517, dark: 0xEF9F27)
    /// Yellow, opposite the memory violet on the color wheel.
    public static let swap = NSColor(light: 0x8A7400, dark: 0xE5D43A)
    /// Where memory and swap overlap on the memory ring.
    public static let memorySwapOverlap = NSColor(light: 0xD85A30, dark: 0xF0997B)
    public static let download = NSColor(light: 0x0F6E56, dark: 0x5DCAA5)
    public static let upload = NSColor(light: 0x993C1D, dark: 0xF0997B)
    public static let disk = NSColor(light: 0x854F0B, dark: 0xFAC775)
    public static let diskWrite = NSColor(light: 0x993556, dark: 0xED93B1)
    public static let battery = NSColor(light: 0x3B6D11, dark: 0x97C459)
    public static let temperature = NSColor(light: 0x712B13, dark: 0xF5C4B3)
    public static let neutral = NSColor(light: 0x5F5E5A, dark: 0xB4B2A9)
}

extension NSColor {
    /// A color that resolves to `light` or `dark` depending on the effective appearance.
    public convenience init(light: UInt32, dark: UInt32) {
        self.init(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            return NSColor(hex: isDark ? dark : light)
        }
    }

    /// Parses `#RRGGBB` (the `#` is optional). Returns nil for anything else.
    public convenience init?(hexString: String) {
        let digits = hexString.hasPrefix("#") ? String(hexString.dropFirst()) : hexString
        guard digits.count == 6, let value = UInt32(digits, radix: 16) else { return nil }
        self.init(hex: value)
    }

    /// `#RRGGBB` in sRGB; nil if the color cannot be converted.
    public var hexString: String? {
        guard let rgb = usingColorSpace(.sRGB) else { return nil }
        func channel(_ value: CGFloat) -> Int { Int((min(max(value, 0), 1) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", channel(rgb.redComponent), channel(rgb.greenComponent), channel(rgb.blueComponent))
    }

    public convenience init(hex: UInt32) {
        self.init(
            srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1
        )
    }
}

extension PaletteColor {
    /// Green, then yellow, then `hot` as `celsius` rises towards `threshold`: green up to 60% of
    /// the threshold, yellow at 80%, `hot` at the threshold.
    public static func heat(celsius: Double, threshold: Double, hot: NSColor) -> NSColor {
        let cool: (light: UInt32, dark: UInt32) = (0x0F6E56, 0x5DCAA5)
        let warm: (light: UInt32, dark: UInt32) = (0xBA7517, 0xEF9F27)
        let low = threshold * 0.6, mid = threshold * 0.8
        return NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            let green = NSColor(hex: isDark ? cool.dark : cool.light)
            let yellow = NSColor(hex: isDark ? warm.dark : warm.light)
            if celsius <= low { return green }
            if celsius <= mid {
                return green.blended(withFraction: (celsius - low) / (mid - low), of: yellow) ?? yellow
            }
            let red = hot.usingColorSpace(.sRGB) ?? hot
            return yellow.blended(withFraction: min((celsius - mid) / max(threshold - mid, 1), 1), of: red) ?? red
        }
    }
}

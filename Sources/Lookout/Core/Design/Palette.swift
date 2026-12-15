import AppKit
import SwiftUI

/// App colors as AppKit colors. Each has a light and a dark value and resolves
/// against the appearance it is drawn in, so the same color works in SwiftUI
/// views and in images drawn for the menu bar.
enum PaletteColor {
    static let cpu = NSColor(light: 0x185FA5, dark: 0x85B7EB)
    static let cpuSystem = NSColor(light: 0xD85A30, dark: 0xF0997B)
    static let memory = NSColor(light: 0x534AB7, dark: 0xAFA9EC)
    static let memoryWired = NSColor(light: 0xD4537E, dark: 0xED93B1)
    static let memoryCompressed = NSColor(light: 0xBA7517, dark: 0xEF9F27)
    static let download = NSColor(light: 0x0F6E56, dark: 0x5DCAA5)
    static let upload = NSColor(light: 0x993C1D, dark: 0xF0997B)
    static let disk = NSColor(light: 0x854F0B, dark: 0xFAC775)
    static let diskWrite = NSColor(light: 0x993556, dark: 0xED93B1)
    static let neutral = NSColor(light: 0x5F5E5A, dark: 0xB4B2A9)
}

/// The same palette for SwiftUI.
enum Palette {
    static let cpu = Color(nsColor: PaletteColor.cpu)
    static let cpuSystem = Color(nsColor: PaletteColor.cpuSystem)
    static let memory = Color(nsColor: PaletteColor.memory)
    static let memoryWired = Color(nsColor: PaletteColor.memoryWired)
    static let memoryCompressed = Color(nsColor: PaletteColor.memoryCompressed)
    static let download = Color(nsColor: PaletteColor.download)
    static let upload = Color(nsColor: PaletteColor.upload)
    static let disk = Color(nsColor: PaletteColor.disk)
    static let diskWrite = Color(nsColor: PaletteColor.diskWrite)
    static let neutral = Color(nsColor: PaletteColor.neutral)

    /// Background of an empty meter or ring track.
    static let track = Color(nsColor: .quaternaryLabelColor)
    static let card = Color(nsColor: .controlBackgroundColor)
    static let cardBorder = Color(nsColor: .separatorColor)
}

extension NSColor {
    /// A color that resolves to `light` or `dark` depending on the effective appearance.
    convenience init(light: UInt32, dark: UInt32) {
        self.init(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            return NSColor(hex: isDark ? dark : light)
        }
    }

    /// Parses `#RRGGBB` (the `#` is optional). Returns nil for anything else.
    convenience init?(hexString: String) {
        let digits = hexString.hasPrefix("#") ? String(hexString.dropFirst()) : hexString
        guard digits.count == 6, let value = UInt32(digits, radix: 16) else { return nil }
        self.init(hex: value)
    }

    /// `#RRGGBB` in sRGB; nil if the color cannot be converted.
    var hexString: String? {
        guard let rgb = usingColorSpace(.sRGB) else { return nil }
        func channel(_ value: CGFloat) -> Int { Int((min(max(value, 0), 1) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", channel(rgb.redComponent), channel(rgb.greenComponent), channel(rgb.blueComponent))
    }

    convenience init(hex: UInt32) {
        self.init(
            srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1
        )
    }
}

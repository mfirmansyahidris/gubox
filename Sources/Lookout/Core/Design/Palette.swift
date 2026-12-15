import AppKit
import SwiftUI

/// App colors. Each one has a light and a dark value and follows the current appearance.
enum Palette {
    static let cpu = Color(light: 0x185FA5, dark: 0x85B7EB)
    static let cpuSystem = Color(light: 0xD85A30, dark: 0xF0997B)
    static let memory = Color(light: 0x534AB7, dark: 0xAFA9EC)
    static let memoryWired = Color(light: 0xD4537E, dark: 0xED93B1)
    static let memoryCompressed = Color(light: 0xBA7517, dark: 0xEF9F27)
    static let download = Color(light: 0x0F6E56, dark: 0x5DCAA5)
    static let upload = Color(light: 0x993C1D, dark: 0xF0997B)
    static let disk = Color(light: 0x854F0B, dark: 0xFAC775)
    static let diskWrite = Color(light: 0x993556, dark: 0xED93B1)
    static let neutral = Color(light: 0x5F5E5A, dark: 0xB4B2A9)

    /// Background of an empty meter or ring track.
    static let track = Color(nsColor: .quaternaryLabelColor)
    static let card = Color(nsColor: .controlBackgroundColor)
    static let cardBorder = Color(nsColor: .separatorColor)
}

extension Color {
    /// A color that resolves to `light` or `dark` depending on the effective appearance.
    init(light: UInt32, dark: UInt32) {
        self.init(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            return NSColor(hex: isDark ? dark : light)
        })
    }
}

private extension NSColor {
    convenience init(hex: UInt32) {
        self.init(
            srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1
        )
    }
}

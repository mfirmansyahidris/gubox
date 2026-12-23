import GuBoxKit
import SwiftUI

/// The same palette for SwiftUI.
enum Palette {
    static let cpu = Color(nsColor: PaletteColor.cpu)
    static let cpuSystem = Color(nsColor: PaletteColor.cpuSystem)
    static let memory = Color(nsColor: PaletteColor.memory)
    static let memoryWired = Color(nsColor: PaletteColor.memoryWired)
    static let memoryCompressed = Color(nsColor: PaletteColor.memoryCompressed)
    static let swap = Color(nsColor: PaletteColor.swap)
    static let download = Color(nsColor: PaletteColor.download)
    static let upload = Color(nsColor: PaletteColor.upload)
    static let disk = Color(nsColor: PaletteColor.disk)
    static let diskWrite = Color(nsColor: PaletteColor.diskWrite)
    static let battery = Color(nsColor: PaletteColor.battery)
    static let temperature = Color(nsColor: PaletteColor.temperature)
    static let neutral = Color(nsColor: PaletteColor.neutral)

    /// Background of an empty meter or ring track.
    static let track = Color(nsColor: .quaternaryLabelColor)
    static let card = Color(nsColor: .controlBackgroundColor)
    static let cardBorder = Color(nsColor: .separatorColor)
}

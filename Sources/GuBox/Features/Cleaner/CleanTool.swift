import GuBoxKit
import SwiftUI

/// The tools of the Cleaner page, in its order.
enum CleanTool: String, CaseIterable {
    case cleanUp, uninstall, startup, largeFiles, duplicates, diskMap, trashReview

    var title: String { L10n.Cleaner.title(rawValue) }
    var detail: String { L10n.Cleaner.detail(rawValue) }

    var symbol: String {
        switch self {
        case .cleanUp: "sparkles"
        case .uninstall: "xmark.app"
        case .startup: "power"
        case .largeFiles: "doc.text.magnifyingglass"
        case .duplicates: "doc.on.doc"
        case .diskMap: "chart.bar.xaxis"
        case .trashReview: "trash"
        }
    }

    var tint: Color {
        switch self {
        case .cleanUp: Palette.memory
        case .uninstall: Palette.cpuSystem
        case .startup: Palette.battery
        case .largeFiles: Palette.cpu
        case .duplicates: Palette.memoryCompressed
        case .diskMap: Palette.download
        case .trashReview: Palette.disk
        }
    }

    /// The rows of the first page. Clean up has a place of its own there.
    static let cards: [[Self]] = [[.uninstall, .startup, .largeFiles], [.duplicates, .diskMap, .trashReview]]

    /// Restore belongs next to what it undoes.
    var movesFiles: Bool { self != .startup && self != .diskMap && self != .trashReview }

    /// macOS keeps a part of the Library from it.
    var readsLibrary: Bool { self == .cleanUp || self == .uninstall || self == .diskMap }
}

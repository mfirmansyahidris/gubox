import GuBoxKit

/// The tools of the Cleaner page, in the order of its list.
enum CleanTool: String, CaseIterable {
    case cleanUp, uninstall, startup, largeFiles, duplicates, diskMap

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
        }
    }

    /// Restore belongs next to what it undoes.
    var movesFiles: Bool { self != .startup && self != .diskMap }

    /// macOS keeps a part of the Library from it.
    var readsLibrary: Bool { self == .cleanUp || self == .uninstall || self == .diskMap }
}

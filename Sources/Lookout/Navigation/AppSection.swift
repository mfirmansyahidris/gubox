import LookoutKit

/// Every page reachable from the sidebar. Add a case here to register a new feature.
enum AppSection: String, CaseIterable, Identifiable, Hashable {
    case home
    case system
    case scroll
    case menuBar
    case diskUsage
    case island
    case settings

    var id: String { rawValue }

    /// Sections listed under "Features" in the sidebar, in order.
    static let features: [AppSection] = [.home, .system, .scroll, .menuBar, .diskUsage, .island]

    /// Features shown as tiles on the home page.
    static let homeFeatures: [AppSection] = [.system, .scroll, .menuBar, .diskUsage, .island]

    var title: String {
        switch self {
        case .home: L10n.Section.home
        case .system: L10n.Section.system
        case .scroll: L10n.Section.scroll
        case .menuBar: L10n.Section.menuBar
        case .diskUsage: L10n.Section.diskUsage
        case .island: L10n.Section.island
        case .settings: L10n.Section.settings
        }
    }

    var summary: String {
        switch self {
        case .system: L10n.Section.systemDescription
        case .scroll: L10n.Section.scrollDescription
        case .menuBar: L10n.Section.menuBarDescription
        case .diskUsage: L10n.Section.diskUsageDescription
        case .island: L10n.Section.islandDescription
        case .home, .settings: ""
        }
    }

    var symbol: String {
        switch self {
        case .home: "square.grid.2x2"
        case .system: "gauge.with.dots.needle.67percent"
        case .scroll: "computermouse"
        case .menuBar: "menubar.rectangle"
        case .diskUsage: "internaldrive"
        case .island: "capsule"
        case .settings: "gearshape"
        }
    }

    /// False while a feature is still being built; the sidebar marks it "Soon".
    var isAvailable: Bool {
        switch self {
        case .home, .system, .menuBar, .settings: true
        case .scroll, .diskUsage, .island: false
        }
    }
}

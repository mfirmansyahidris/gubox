import GuBoxKit

/// Every page reachable from the sidebar. Add a case here to register a new feature.
enum AppSection: String, CaseIterable, Identifiable, Hashable {
    /// Shown as "Overview".
    case home
    case scroll
    case menuBar
    case island
    case voice
    case network
    case cleaner
    /// Shown as "MCP".
    case agent
    case settings

    var id: String { rawValue }

    /// Every section listed in the sidebar above Settings, in order.
    static let features: [AppSection] = [.home, .menuBar, .scroll, .island, .voice, .network, .cleaner, .agent]

    /// Usable on this Mac: part of the dashboard, or its feature app is installed.
    @MainActor
    func isInstalled(in catalog: FeatureCatalog) -> Bool {
        feature.map(catalog.isInstalled) ?? true
    }

    var title: String {
        switch self {
        case .home: L10n.Section.home
        case .scroll: L10n.Section.scroll
        case .menuBar: L10n.Section.menuBar
        case .island: L10n.Section.island
        case .voice: L10n.Section.voice
        case .network: L10n.Section.network
        case .cleaner: L10n.Section.cleaner
        case .agent: L10n.Section.agent
        case .settings: L10n.Section.settings
        }
    }

    var summary: String {
        switch self {
        case .scroll: L10n.Section.scrollDescription
        case .menuBar: L10n.Section.menuBarDescription
        case .island: L10n.Section.islandDescription
        case .voice: L10n.Section.voiceDescription
        case .home, .network, .cleaner, .agent, .settings: ""
        }
    }

    var symbol: String {
        switch self {
        case .home: "square.grid.2x2"
        case .scroll: "computermouse"
        case .menuBar: "menubar.rectangle"
        case .island: "capsule"
        case .voice: "person.wave.2"
        case .network: "network"
        case .cleaner: "wind"
        case .agent: "powerplug"
        case .settings: "gearshape"
        }
    }

    /// The separately installed app behind this section, if it has one. Sections without
    /// one (Home, Network, Cleaner, MCP, Settings) are part of the dashboard itself.
    var feature: GuBoxFeature? {
        switch self {
        case .menuBar: .menuBar
        case .scroll: .scroll
        case .island: .island
        case .voice: .voice
        case .home, .network, .cleaner, .agent, .settings: nil
        }
    }
}

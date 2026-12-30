import GuBoxKit

/// Every page reachable from the sidebar. Add a case here to register a new feature.
enum AppSection: String, CaseIterable, Identifiable, Hashable {
    /// Shown as "Overview".
    case home
    case scroll
    case menuBar
    case island
    case voice
    case android
    case network
    case cleaner
    /// Shown as "MCP".
    case agent
    case settings

    var id: String { rawValue }

    /// Every section listed in the sidebar above Settings, in order.
    static let features: [AppSection] = [.home, .menuBar, .scroll, .island, .voice, .android, .network, .cleaner, .agent]

    /// Usable on this Mac: always there, or added by the user.
    @MainActor
    func isInstalled(in catalog: FeatureCatalog) -> Bool {
        if let page { return catalog.pages.contains(page) }
        return feature.map(catalog.isInstalled) ?? true
    }

    /// False for what is always there.
    var isOptional: Bool { feature != nil || page != nil }

    var title: String {
        switch self {
        case .home: L10n.Section.home
        case .scroll: L10n.Section.scroll
        case .menuBar: L10n.Section.menuBar
        case .island: L10n.Section.island
        case .voice: L10n.Section.voice
        case .android: L10n.Section.android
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
        case .android: L10n.Section.androidDescription
        case .network: L10n.Section.networkDescription
        case .cleaner: L10n.Section.cleanerDescription
        case .agent: L10n.Section.agentDescription
        case .home, .settings: ""
        }
    }

    var symbol: String {
        switch self {
        case .home: "square.grid.2x2"
        case .scroll: "computermouse"
        case .menuBar: "menubar.rectangle"
        case .island: "capsule"
        case .voice: "person.wave.2"
        case .android: "iphone.gen1"
        case .network: "network"
        case .cleaner: "wind"
        case .agent: "powerplug"
        case .settings: "gearshape"
        }
    }

    /// The helper app behind this section, if it has one.
    var feature: GuBoxFeature? {
        switch self {
        case .menuBar: .menuBar
        case .scroll: .scroll
        case .island: .island
        case .voice: .voice
        case .android: .android
        case .home, .network, .cleaner, .agent, .settings: nil
        }
    }

    /// For the features without a helper app, which are only a page of the dashboard.
    var page: GuBoxPage? {
        switch self {
        case .network: .network
        case .cleaner: .cleaner
        case .agent: .agent
        case .home, .menuBar, .scroll, .island, .voice, .android, .settings: nil
        }
    }
}

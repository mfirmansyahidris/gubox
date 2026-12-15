import AppKit
import Observation

/// User preferences, persisted in `UserDefaults`.
@MainActor
@Observable
final class AppSettings {
    var appearance: AppearanceMode {
        didSet {
            defaults.set(appearance.rawValue, forKey: Keys.appearance)
            applyAppearance()
        }
    }

    var refreshInterval: RefreshInterval {
        didSet { defaults.set(refreshInterval.rawValue, forKey: Keys.refreshInterval) }
    }

    /// Menu bar settings per metric. Missing entries use `StatusItemConfig.defaults(for:)`.
    private(set) var statusItemConfigs: [StatusMetric: StatusItemConfig] {
        didSet { saveStatusItemConfigs() }
    }

    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        appearance = defaults.string(forKey: Keys.appearance)
            .flatMap(AppearanceMode.init(rawValue:)) ?? .system
        refreshInterval = RefreshInterval(rawValue: defaults.integer(forKey: Keys.refreshInterval))
            ?? .oneSecond
        statusItemConfigs = Self.loadStatusItemConfigs(from: defaults)
    }

    func statusConfig(for metric: StatusMetric) -> StatusItemConfig {
        statusItemConfigs[metric] ?? .defaults(for: metric)
    }

    func updateStatusConfig(for metric: StatusMetric, _ change: (inout StatusItemConfig) -> Void) {
        var config = statusConfig(for: metric)
        change(&config)
        statusItemConfigs[metric] = config
    }

    func resetStatusConfig(for metric: StatusMetric) {
        statusItemConfigs[metric] = nil
    }

    /// Metrics shown in the menu bar, in display order, with their settings.
    var visibleStatusItems: [(metric: StatusMetric, config: StatusItemConfig)] {
        StatusMetric.allCases
            .map { ($0, statusConfig(for: $0)) }
            .filter { $0.1.isVisible && $0.1.hasContent(for: $0.0) }
    }

    private func saveStatusItemConfigs() {
        let keyed = Dictionary(uniqueKeysWithValues: statusItemConfigs.map { ($0.key.rawValue, $0.value) })
        if let data = try? JSONEncoder().encode(keyed) {
            defaults.set(data, forKey: Keys.statusItemConfigs)
        }
    }

    private static func loadStatusItemConfigs(from defaults: UserDefaults) -> [StatusMetric: StatusItemConfig] {
        guard let data = defaults.data(forKey: Keys.statusItemConfigs),
              let keyed = try? JSONDecoder().decode([String: StatusItemConfig].self, from: data) else {
            return [:]
        }
        var configs: [StatusMetric: StatusItemConfig] = [:]
        for (key, config) in keyed {
            if let metric = StatusMetric(rawValue: key) {
                configs[metric] = config
            }
        }
        return configs
    }

    /// Applies the appearance to every window of the app.
    func applyAppearance() {
        NSApp?.appearance = appearance.nsAppearance
    }

    private enum Keys {
        static let appearance = "settings.appearance"
        static let refreshInterval = "settings.refreshInterval"
        static let statusItemConfigs = "settings.statusItem.configs"
    }
}

enum AppearanceMode: String, CaseIterable, Identifiable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: L10n.Settings.appearanceSystem
        case .light: L10n.Settings.appearanceLight
        case .dark: L10n.Settings.appearanceDark
        }
    }

    var nsAppearance: NSAppearance? {
        switch self {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }
}

enum RefreshInterval: Int, CaseIterable, Identifiable {
    case oneSecond = 1
    case twoSeconds = 2
    case fiveSeconds = 5

    var id: Int { rawValue }
    var duration: Duration { .seconds(rawValue) }
    var title: String { L10n.Settings.seconds(rawValue) }
}

import AppKit
import Observation

/// User preferences, persisted in `UserDefaults`.
@MainActor
@Observable
public final class AppSettings {
    public var appearance: AppearanceMode {
        didSet {
            applyAppearance()
            persist { $0.set(appearance.rawValue, forKey: Keys.appearance) }
        }
    }

    public var refreshInterval: RefreshInterval {
        didSet { persist { $0.set(refreshInterval.rawValue, forKey: Keys.refreshInterval) } }
    }

    /// Menu bar settings per metric. Missing entries use `StatusItemConfig.defaults(for:)`.
    public private(set) var statusItemConfigs: [StatusMetric: StatusItemConfig] {
        didSet { persist(saveStatusItemConfigs) }
    }

    @ObservationIgnored private let defaults: UserDefaults
    /// Set while reading back changes another process made, so they are not written again.
    @ObservationIgnored private var isReloading = false

    public init(defaults: UserDefaults = LookoutProcess.sharedDefaults) {
        self.defaults = defaults
        appearance = defaults.string(forKey: Keys.appearance)
            .flatMap(AppearanceMode.init(rawValue:)) ?? .system
        refreshInterval = RefreshInterval(rawValue: defaults.integer(forKey: Keys.refreshInterval))
            ?? .oneSecond
        statusItemConfigs = Self.loadStatusItemConfigs(from: defaults)
    }

    public func statusConfig(for metric: StatusMetric) -> StatusItemConfig {
        statusItemConfigs[metric] ?? .defaults(for: metric)
    }

    public func updateStatusConfig(for metric: StatusMetric, _ change: (inout StatusItemConfig) -> Void) {
        var config = statusConfig(for: metric)
        change(&config)
        statusItemConfigs[metric] = config
    }

    public func resetStatusConfig(for metric: StatusMetric) {
        statusItemConfigs[metric] = nil
    }

    /// Metrics shown in the menu bar, in display order, with their settings.
    public var visibleStatusItems: [(metric: StatusMetric, config: StatusItemConfig)] {
        StatusMetric.allCases
            .map { ($0, statusConfig(for: $0)) }
            .filter { $0.1.isVisible && $0.1.hasContent(for: $0.0) }
    }

    /// Reads every value again. Helpers call this when the dashboard reports a change.
    public func reload() {
        isReloading = true
        defer { isReloading = false }
        appearance = defaults.string(forKey: Keys.appearance)
            .flatMap(AppearanceMode.init(rawValue:)) ?? .system
        refreshInterval = RefreshInterval(rawValue: defaults.integer(forKey: Keys.refreshInterval))
            ?? .oneSecond
        let configs = Self.loadStatusItemConfigs(from: defaults)
        if configs != statusItemConfigs {
            statusItemConfigs = configs
        }
    }

    /// Writes a change and tells the other Lookout processes about it.
    private func persist(_ write: (UserDefaults) -> Void) {
        guard !isReloading else { return }
        write(defaults)
        LookoutMessage.settingsChanged.post()
    }

    private func saveStatusItemConfigs(to defaults: UserDefaults) {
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
    public func applyAppearance() {
        NSApp?.appearance = appearance.nsAppearance
    }

    private enum Keys {
        static let appearance = "settings.appearance"
        static let refreshInterval = "settings.refreshInterval"
        static let statusItemConfigs = "settings.statusItem.configs"
    }
}

public enum AppearanceMode: String, CaseIterable, Identifiable, Sendable {
    case system
    case light
    case dark

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .system: L10n.Settings.appearanceSystem
        case .light: L10n.Settings.appearanceLight
        case .dark: L10n.Settings.appearanceDark
        }
    }

    public var nsAppearance: NSAppearance? {
        switch self {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }
}

public enum RefreshInterval: Int, CaseIterable, Identifiable, Sendable {
    case oneSecond = 1
    case twoSeconds = 2
    case fiveSeconds = 5

    public var id: Int { rawValue }
    public var duration: Duration { .seconds(rawValue) }
    public var title: String { L10n.Settings.seconds(rawValue) }
}

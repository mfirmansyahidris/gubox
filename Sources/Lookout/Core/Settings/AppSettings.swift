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

    var statusItemStyle: StatusItemStyle {
        didSet { defaults.set(statusItemStyle.rawValue, forKey: Keys.statusItemStyle) }
    }

    var statusMetrics: Set<StatusMetric> {
        didSet { defaults.set(statusMetrics.map(\.rawValue).sorted(), forKey: Keys.statusMetrics) }
    }

    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        appearance = defaults.string(forKey: Keys.appearance)
            .flatMap(AppearanceMode.init(rawValue:)) ?? .system
        refreshInterval = RefreshInterval(rawValue: defaults.integer(forKey: Keys.refreshInterval))
            ?? .oneSecond
        statusItemStyle = defaults.string(forKey: Keys.statusItemStyle)
            .flatMap(StatusItemStyle.init(rawValue:)) ?? .text
        statusMetrics = defaults.stringArray(forKey: Keys.statusMetrics)
            .map { Set($0.compactMap(StatusMetric.init(rawValue:))) } ?? [.cpu, .memory, .network]
    }

    /// Selected menu bar metrics in display order.
    var orderedStatusMetrics: [StatusMetric] {
        StatusMetric.allCases.filter(statusMetrics.contains)
    }

    func setStatusMetric(_ metric: StatusMetric, enabled: Bool) {
        if enabled {
            statusMetrics.insert(metric)
        } else {
            statusMetrics.remove(metric)
        }
    }

    /// Applies the appearance to every window of the app.
    func applyAppearance() {
        NSApp?.appearance = appearance.nsAppearance
    }

    private enum Keys {
        static let appearance = "settings.appearance"
        static let refreshInterval = "settings.refreshInterval"
        static let statusItemStyle = "settings.statusItem.style"
        static let statusMetrics = "settings.statusItem.metrics"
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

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

    public var temperatureUnit: TemperatureUnit {
        didSet { persist { $0.set(temperatureUnit.rawValue, forKey: Keys.temperatureUnit) } }
    }

    public var statusItemLayout: StatusItemLayout {
        didSet { persist { $0.set(statusItemLayout.rawValue, forKey: Keys.statusItemLayout) } }
    }

    /// Gap between metrics when they are grouped, in points.
    public var statusItemGap: Int {
        didSet { persist { $0.set(statusItemGap, forKey: Keys.statusItemGap) } }
    }

    /// Hides the menu bar icons left of guBOX's divider until its arrow is clicked.
    public var menuBarCollapseEnabled: Bool {
        didSet { persist { $0.set(menuBarCollapseEnabled, forKey: Keys.menuBarCollapse) } }
    }

    /// Collapses again this long after the icons were shown.
    public var menuBarAutoCollapse: AutoCollapseDelay {
        didSet { persist { $0.set(menuBarAutoCollapse.rawValue, forKey: Keys.menuBarAutoCollapse) } }
    }

    /// Scroll direction per device, applied by the Scroll helper.
    public var scroll: ScrollSettings {
        didSet { persist { scroll.save(to: $0) } }
    }

    /// The notch island: shape, animation, light, behaviour and tabs, applied by its helper.
    public var island: IslandSettings {
        didSet { persist { island.save(to: $0) } }
    }

    /// Whose voice guBOX Mic lets through, applied by the Voice helper.
    public var voice: VoiceSettings {
        didSet { persist { voice.save(to: $0) } }
    }

    /// The Android helper shows a connected phone in Finder.
    public var androidShowsInFinder: Bool {
        didSet { persist { AndroidSettings.setShowsInFinder(androidShowsInFinder, in: $0) } }
    }

    /// The user's menu bar items, in display order (left to right).
    public private(set) var statusItems: [StatusItemEntry] {
        didSet { persist(saveStatusItems) }
    }

    @ObservationIgnored private let defaults: UserDefaults
    /// Set while reading back changes another process made, so they are not written again.
    @ObservationIgnored private var isReloading = false

    public init(defaults: UserDefaults = GuBoxProcess.sharedDefaults) {
        self.defaults = defaults
        appearance = defaults.string(forKey: Keys.appearance)
            .flatMap(AppearanceMode.init(rawValue:)) ?? .system
        refreshInterval = RefreshInterval(rawValue: defaults.integer(forKey: Keys.refreshInterval))
            ?? .oneSecond
        temperatureUnit = TemperatureUnit.load(from: defaults)
        statusItemLayout = Self.loadLayout(from: defaults)
        statusItemGap = Self.loadGap(from: defaults)
        menuBarCollapseEnabled = defaults.bool(forKey: Keys.menuBarCollapse)
        menuBarAutoCollapse = Self.loadAutoCollapse(from: defaults)
        scroll = ScrollSettings.load(from: defaults)
        island = IslandSettings.load(from: defaults)
        voice = VoiceSettings.load(from: defaults)
        androidShowsInFinder = AndroidSettings.showsInFinder(in: defaults)
        statusItems = Self.loadStatusItems(from: defaults)
    }

    // MARK: - Menu bar items

    /// Items that are switched on and draw something, in display order.
    public var visibleStatusItems: [StatusItemEntry] {
        statusItems.filter { $0.config.isVisible && $0.config.hasContent(for: $0.metric) }
    }

    /// Catalog entries not yet in the list.
    public var addableStatusMetrics: [StatusMetric] {
        StatusMetric.allCases.filter { metric in !statusItems.contains { $0.metric == metric } }
    }

    public func statusConfig(for metric: StatusMetric) -> StatusItemConfig {
        statusItems.first { $0.metric == metric }?.config ?? .defaults(for: metric)
    }

    public func updateStatusConfig(for metric: StatusMetric, _ change: (inout StatusItemConfig) -> Void) {
        guard let index = statusItems.firstIndex(where: { $0.metric == metric }) else { return }
        change(&statusItems[index].config)
    }

    public func resetStatusConfig(for metric: StatusMetric) {
        updateStatusConfig(for: metric) { $0 = .defaults(for: metric) }
    }

    public func addStatusItem(_ metric: StatusMetric) {
        guard !statusItems.contains(where: { $0.metric == metric }) else { return }
        statusItems.append(StatusItemEntry(metric: metric))
    }

    public func removeStatusItem(_ metric: StatusMetric) {
        statusItems.removeAll { $0.metric == metric }
    }

    public func moveStatusItems(fromOffsets source: IndexSet, toOffset destination: Int) {
        var items = statusItems
        let moving = source.map { items[$0] }
        let insertAt = destination - source.filter { $0 < destination }.count
        for index in source.sorted(by: >) { items.remove(at: index) }
        items.insert(contentsOf: moving, at: insertAt)
        statusItems = items
    }

    /// Puts the visible items in `visibleOrder` (as dragged in the menu bar); hidden
    /// items keep their slots between them.
    public func setVisibleStatusOrder(_ visibleOrder: [StatusMetric]) {
        var queue = visibleOrder[...]
        let visible = Set(visibleOrder)
        let reordered = statusItems.map { entry -> StatusItemEntry in
            guard visible.contains(entry.metric), let next = queue.popFirst(),
                  let replacement = statusItems.first(where: { $0.metric == next }) else { return entry }
            return replacement
        }
        if reordered != statusItems {
            statusItems = reordered
        }
    }

    // MARK: - Sync

    /// Reads every value again. Called when another guBOX process reports a change.
    public func reload() {
        isReloading = true
        defer { isReloading = false }
        appearance = defaults.string(forKey: Keys.appearance)
            .flatMap(AppearanceMode.init(rawValue:)) ?? .system
        refreshInterval = RefreshInterval(rawValue: defaults.integer(forKey: Keys.refreshInterval))
            ?? .oneSecond
        let unit = TemperatureUnit.load(from: defaults)
        if unit != temperatureUnit {
            temperatureUnit = unit
        }
        let layout = Self.loadLayout(from: defaults)
        if layout != statusItemLayout {
            statusItemLayout = layout
        }
        let gap = Self.loadGap(from: defaults)
        if gap != statusItemGap {
            statusItemGap = gap
        }
        let collapse = defaults.bool(forKey: Keys.menuBarCollapse)
        if collapse != menuBarCollapseEnabled {
            menuBarCollapseEnabled = collapse
        }
        let autoCollapse = Self.loadAutoCollapse(from: defaults)
        if autoCollapse != menuBarAutoCollapse {
            menuBarAutoCollapse = autoCollapse
        }
        let scroll = ScrollSettings.load(from: defaults)
        if scroll != self.scroll {
            self.scroll = scroll
        }
        let island = IslandSettings.load(from: defaults)
        if island != self.island {
            self.island = island
        }
        let voice = VoiceSettings.load(from: defaults)
        if voice != self.voice {
            self.voice = voice
        }
        let showsInFinder = AndroidSettings.showsInFinder(in: defaults)
        if showsInFinder != androidShowsInFinder {
            androidShowsInFinder = showsInFinder
        }
        let items = Self.loadStatusItems(from: defaults)
        if items != statusItems {
            statusItems = items
        }
    }

    /// Writes a change and tells the other guBOX processes about it.
    private func persist(_ write: (UserDefaults) -> Void) {
        guard !isReloading else { return }
        write(defaults)
        GuBoxMessage.settingsChanged.post()
    }

    private func saveStatusItems(to defaults: UserDefaults) {
        if let data = try? JSONEncoder().encode(statusItems) {
            defaults.set(data, forKey: Keys.statusItems)
        }
    }

    private static func loadAutoCollapse(from defaults: UserDefaults) -> AutoCollapseDelay {
        guard defaults.object(forKey: Keys.menuBarAutoCollapse) != nil else { return .tenSeconds }
        return AutoCollapseDelay(rawValue: defaults.integer(forKey: Keys.menuBarAutoCollapse)) ?? .tenSeconds
    }

    private static func loadLayout(from defaults: UserDefaults) -> StatusItemLayout {
        defaults.string(forKey: Keys.statusItemLayout).flatMap(StatusItemLayout.init(rawValue:)) ?? .grouped
    }

    private static func loadGap(from defaults: UserDefaults) -> Int {
        guard let value = defaults.object(forKey: Keys.statusItemGap) as? Int else { return StatusItemLayout.defaultGap }
        return min(max(value, StatusItemLayout.gapRange.lowerBound), StatusItemLayout.gapRange.upperBound)
    }

    private static func loadStatusItems(from defaults: UserDefaults) -> [StatusItemEntry] {
        if let data = defaults.data(forKey: Keys.statusItems),
           let items = try? JSONDecoder().decode([StatusItemEntry].self, from: data) {
            return items
        }
        return migratedStatusItems(from: defaults) ?? StatusMetric.defaultItems.map { StatusItemEntry(metric: $0) }
    }

    /// Settings from before the item list: a config per fixed metric. Disk showed
    /// capacity then; it becomes disk activity, which is what users asked to see.
    private static func migratedStatusItems(from defaults: UserDefaults) -> [StatusItemEntry]? {
        guard let data = defaults.data(forKey: Keys.legacyStatusItemConfigs),
              let legacy = try? JSONDecoder().decode([String: StatusItemConfig].self, from: data) else {
            return nil
        }
        var items = StatusMetric.defaultItems.map { StatusItemEntry(metric: $0, config: legacy[$0.rawValue]) }
        if let disk = legacy["disk"] {
            items.append(StatusItemEntry(metric: .diskActivity, config: disk))
        }
        return items
    }

    /// Applies the appearance to every window of the app.
    public func applyAppearance() {
        NSApp?.appearance = appearance.nsAppearance
    }

    private enum Keys {
        static let appearance = "settings.appearance"
        static let refreshInterval = "settings.refreshInterval"
        static let temperatureUnit = TemperatureUnit.key
        static let statusItems = "settings.statusItem.items"
        static let statusItemLayout = "settings.statusItem.layout"
        static let statusItemGap = "settings.statusItem.gap"
        static let menuBarCollapse = "settings.menuBar.collapse"
        static let menuBarAutoCollapse = "settings.menuBar.autoCollapse"
        static let legacyStatusItemConfigs = "settings.statusItem.configs"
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

public enum AutoCollapseDelay: Int, CaseIterable, Identifiable, Sendable {
    case never = 0
    case fiveSeconds = 5
    case tenSeconds = 10
    case thirtySeconds = 30
    case oneMinute = 60

    public var id: Int { rawValue }
    public var duration: Duration? { self == .never ? nil : .seconds(rawValue) }
    public var title: String { self == .never ? L10n.MenuBar.never : L10n.Settings.seconds(rawValue) }
}

public enum RefreshInterval: Int, CaseIterable, Identifiable, Sendable {
    case oneSecond = 1
    case twoSeconds = 2
    case fiveSeconds = 5

    public var id: Int { rawValue }
    public var duration: Duration { .seconds(rawValue) }
    public var title: String { L10n.Settings.seconds(rawValue) }
}

/// How temperatures are shown. Readings and thresholds are always stored in °C.
public enum TemperatureUnit: String, CaseIterable, Identifiable, Sendable {
    case celsius
    case fahrenheit

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .celsius: L10n.Settings.celsius
        case .fahrenheit: L10n.Settings.fahrenheit
        }
    }

    static let key = "settings.temperatureUnit"

    static func load(from defaults: UserDefaults) -> TemperatureUnit {
        defaults.string(forKey: key).flatMap(TemperatureUnit.init(rawValue:)) ?? .celsius
    }

    /// The unit the user chose, read fresh so every process follows changes.
    public static var current: TemperatureUnit { load(from: GuBoxProcess.sharedDefaults) }

    /// A °C value in this unit.
    public func value(_ celsius: Double) -> Double {
        self == .celsius ? celsius : celsius * 9 / 5 + 32
    }
}

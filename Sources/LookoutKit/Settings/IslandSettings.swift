import Foundation

/// How the island opens and closes.
public enum IslandAnimation: String, CaseIterable, Identifiable, Sendable {
    /// The notch widens, then drops down with a spring.
    case grow
    /// The whole island slides down from behind the menu bar.
    case slide
    /// The island fades in while growing slightly.
    case fade

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .grow: L10n.Island.animationGrow
        case .slide: L10n.Island.animationSlide
        case .fade: L10n.Island.animationFade
        }
    }
}

/// Which screen the island shows on.
public enum IslandScreen: String, CaseIterable, Identifiable, Sendable {
    /// The screen with a notch (the built-in display), or the main screen without one.
    case notched
    /// The screen the pointer is on, so the island follows where you work.
    case cursor
    /// The primary display, the one with the menu bar in Displays settings.
    case main

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .notched: L10n.Island.screenNotched
        case .cursor: L10n.Island.screenCursor
        case .main: L10n.Island.screenMain
        }
    }
}

/// What stands in for the notch on a screen without one.
public enum IslandNoNotch: String, CaseIterable, Identifiable, Sendable {
    /// An unseen area in the middle of the menu bar, with a thin mark.
    case mark
    /// The same area, unmarked.
    case hidden
    /// No area: the menu bar is left alone and the hotkey opens the island.
    case hotkeyOnly

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .mark: L10n.Island.noNotchMark
        case .hidden: L10n.Island.noNotchHidden
        case .hotkeyOnly: L10n.Island.noNotchHotkey
        }
    }
}

/// The light along the island's edge while it opens and closes.
public enum IslandLightStyle: String, CaseIterable, Identifiable, Sendable {
    /// Two lights start below the camera and spread to each side.
    case split
    /// One light runs once around the notch.
    case orbit
    /// Only the bottom edge lights up.
    case bottom
    /// A shimmer keeps flowing around the edge.
    case shimmer

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .split: L10n.Island.lightSplit
        case .orbit: L10n.Island.lightOrbit
        case .bottom: L10n.Island.lightBottom
        case .shimmer: L10n.Island.lightShimmer
        }
    }
}

public enum IslandLightColor: String, CaseIterable, Identifiable, Sendable {
    case white
    case rainbow
    /// `IslandSettings.lightCustomColor`.
    case custom

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .white: L10n.Island.colorWhite
        case .rainbow: L10n.Island.colorRainbow
        case .custom: L10n.Island.colorCustom
        }
    }
}

/// What opens the island.
public enum IslandTrigger: String, CaseIterable, Identifiable, Sendable {
    /// A click on the camera housing.
    case click
    /// The pointer resting on the camera housing.
    case hover

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .click: L10n.Island.triggerClick
        case .hover: L10n.Island.triggerHover
        }
    }
}

/// A permission macOS asks for before a tab can show its content.
public enum IslandPermission: String, Sendable {
    case calendar, reminders, automation, desktopFolder

    public var title: String {
        switch self {
        case .calendar: L10n.Island.permissionCalendar
        case .reminders: L10n.Island.permissionReminders
        case .automation: L10n.Island.permissionAutomation
        case .desktopFolder: L10n.Island.permissionDesktop
        }
    }
}

/// Which side of the camera a tab's icon sits on.
public enum IslandSide: String, CaseIterable, Identifiable, Codable, Sendable {
    case left, right

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .left: L10n.Island.sideLeft
        case .right: L10n.Island.sideRight
        }
    }
}

/// A round button of the Features tab: one quick action each.
public enum IslandButtonKind: String, CaseIterable, Identifiable, Codable, Sendable {
    case keepAwake, timer, stopwatch, clock

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .keepAwake: L10n.Island.buttonKeepAwake
        case .timer: L10n.Island.buttonTimer
        case .stopwatch: L10n.Island.buttonStopwatch
        case .clock: L10n.Island.buttonClock
        }
    }

    public var symbol: String {
        switch self {
        case .keepAwake: "cup.and.saucer"
        case .timer: "timer"
        case .stopwatch: "stopwatch"
        case .clock: "alarm"
        }
    }

    public var caption: String {
        switch self {
        case .keepAwake: L10n.Island.buttonKeepAwakeCaption
        case .timer: L10n.Island.buttonTimerCaption
        case .stopwatch: L10n.Island.buttonStopwatchCaption
        case .clock: L10n.Island.buttonClockCaption
        }
    }
}

/// A tab of the island: one full-size view each, below the buttons.
public enum IslandTabKind: String, CaseIterable, Identifiable, Codable, Sendable {
    case terminal, note, shelf, launcher, snippets, features, clipboard, screenshots, agenda, reminders, nowPlaying

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .terminal: L10n.Island.tabTerminal
        case .features: L10n.Island.tabFeatures
        case .shelf: L10n.Island.tabShelf
        case .note: L10n.Island.tabNote
        case .clipboard: L10n.Island.tabClipboard
        case .launcher: L10n.Island.tabLauncher
        case .snippets: L10n.Island.tabSnippets
        case .screenshots: L10n.Island.tabScreenshots
        case .agenda: L10n.Island.tabAgenda
        case .reminders: L10n.Island.tabReminders
        case .nowPlaying: L10n.Island.tabNowPlaying
        }
    }

    public var caption: String {
        switch self {
        case .terminal: L10n.Island.tabTerminalCaption
        case .features: L10n.Island.tabFeaturesCaption
        case .shelf: L10n.Island.tabShelfCaption
        case .note: L10n.Island.tabNoteCaption
        case .clipboard: L10n.Island.tabClipboardCaption
        case .launcher: L10n.Island.tabLauncherCaption
        case .snippets: L10n.Island.tabSnippetsCaption
        case .screenshots: L10n.Island.tabScreenshotsCaption
        case .agenda: L10n.Island.tabAgendaCaption
        case .reminders: L10n.Island.tabRemindersCaption
        case .nowPlaying: L10n.Island.tabNowPlayingCaption
        }
    }

    /// SF Symbol shown in the island and in the dashboard.
    public var symbol: String {
        switch self {
        case .terminal: "terminal"
        case .features: "circle.grid.2x2"
        case .shelf: "tray.and.arrow.down"
        case .note: "note.text"
        case .clipboard: "doc.on.clipboard"
        case .launcher: "square.grid.2x2"
        case .snippets: "text.quote"
        case .screenshots: "camera.viewfinder"
        case .agenda: "calendar"
        case .reminders: "checklist"
        case .nowPlaying: "music.note"
        }
    }

    /// What macOS asks before the tab can show anything, if anything.
    public var permission: IslandPermission? {
        switch self {
        case .screenshots: .desktopFolder
        case .agenda: .calendar
        case .reminders: .reminders
        case .nowPlaying: .automation
        case .terminal, .features, .shelf, .note, .clipboard, .launcher, .snippets: nil
        }
    }

    /// A tab the island opens on when nothing new happened elsewhere: the terminal or the
    /// launcher, whichever was picked last.
    public var isHome: Bool { self == .terminal || self == .launcher }
}

public struct IslandTab: Equatable, Identifiable, Codable, Sendable {
    public var kind: IslandTabKind
    public var side: IslandSide
    public var isVisible: Bool

    public var id: IslandTabKind { kind }

    public init(kind: IslandTabKind, side: IslandSide, isVisible: Bool = true) {
        self.kind = kind
        self.side = side
        self.isVisible = isVisible
    }

    /// Work tabs on the left of the camera, the rest on the right. Tabs that need a
    /// permission, and clipboard history (macOS Tahoe has its own), start switched off.
    /// At most this many tabs show at once, and at most `maxPerSide` on one side of the
    /// camera, so the icons fit beside it even in the narrowest window.
    public static let maxVisible = 6
    public static let maxPerSide = 4

    public static let defaults: [IslandTab] = IslandTabKind.allCases.map { kind in
        let left: Set<IslandTabKind> = [.terminal, .note, .shelf]
        return IslandTab(kind: kind, side: left.contains(kind) ? .left : .right,
                         isVisible: kind.permission == nil && kind != .clipboard)
    }
}

public struct IslandButton: Equatable, Identifiable, Codable, Sendable {
    public var kind: IslandButtonKind
    public var isVisible: Bool

    public var id: IslandButtonKind { kind }

    public init(kind: IslandButtonKind, isVisible: Bool = true) {
        self.kind = kind
        self.isVisible = isVisible
    }

    public static let defaults: [IslandButton] = IslandButtonKind.allCases.map { kind in
        IslandButton(kind: kind, isVisible: kind != .clock)
    }
}

/// An sRGB colour stored as "#RRGGBB".
public struct HexColor: Equatable, Sendable {
    public var red: Double
    public var green: Double
    public var blue: Double

    public init(red: Double, green: Double, blue: Double) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    public init?(hex: String) {
        var text = hex.trimmingCharacters(in: .whitespaces)
        if text.hasPrefix("#") { text.removeFirst() }
        guard text.count == 6, let value = UInt32(text, radix: 16) else { return nil }
        red = Double((value >> 16) & 0xFF) / 255
        green = Double((value >> 8) & 0xFF) / 255
        blue = Double(value & 0xFF) / 255
    }

    public var hex: String {
        func byte(_ component: Double) -> Int { Int((min(max(component, 0), 1) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", byte(red), byte(green), byte(blue))
    }

    public static let black = HexColor(red: 0, green: 0, blue: 0)
    public static let white = HexColor(red: 1, green: 1, blue: 1)
}

/// The Island feature's settings, read by its helper and edited in the dashboard.
public struct IslandSettings: Equatable, Sendable {
    // Shape. nil width or height: match this Mac's notch.
    public var notchWidth: Double?
    public var notchHeight: Double?
    public var bottomRadius: Double = 10
    public var color: HexColor = .black
    /// The open island's width, and the height of its window below the tab icons.
    public var windowWidth: Double = 760
    public var windowHeight: Double = 270

    // Animation and light.
    public var openAnimation: IslandAnimation = .grow
    /// How long opening, closing and the light take, against the default: 0.5 twice as
    /// fast, 2 twice as slow.
    public var animationPace: Double = 1
    public var lightEnabled = true
    public var lightStyle: IslandLightStyle = .split
    public var lightColor: IslandLightColor = .white
    public var lightCustomColor: HexColor = HexColor(hex: "#0A84FF")!
    public var lightWidth: Double = 1

    // Behaviour.
    /// Off: the notch does nothing at all; nothing opens the island.
    public var isEnabled = true
    public var trigger: IslandTrigger = .click
    public var screen: IslandScreen = .notched
    public var noNotch: IslandNoNotch = .mark
    /// With the click trigger, a short light along the notch when the pointer rests on it.
    public var hoverHint = true
    /// Seconds the pointer rests on the notch before the island opens (or the hint shows).
    public var hoverDelay: Double = 0.15
    public var closeOnFocusLoss = true
    /// Control-backtick opens and closes the island.
    public var hotkeyEnabled = true

    // Content.
    public var buttons: [IslandButton] = IslandButton.defaults
    public var tabs: [IslandTab] = IslandTab.defaults
    public var terminalFontSize: Double = 12
    public var terminalScrollback: Int = 5000

    public init() {}

    public static let widthRange: ClosedRange<Double> = 120...400
    public static let heightRange: ClosedRange<Double> = 24...60
    public static let windowWidthRange: ClosedRange<Double> = 520...1200
    public static let windowHeightRange: ClosedRange<Double> = 160...600
    public static let animationPaceRange: ClosedRange<Double> = 0.5...2
    public static let radiusRange: ClosedRange<Double> = 0...24
    public static let lightWidthRange: ClosedRange<Double> = 0.5...3
    public static let hoverDelayRange: ClosedRange<Double> = 0...1
    public static let fontSizeRange: ClosedRange<Double> = 10...18
    public static let scrollbackChoices = [1000, 5000, 10000, 50000]

    private enum Keys {
        static let width = "settings.island.notchWidth"
        static let height = "settings.island.notchHeight"
        static let radius = "settings.island.bottomRadius"
        static let color = "settings.island.color"
        static let windowWidth = "settings.island.window.width"
        static let windowHeight = "settings.island.window.height"
        static let animation = "settings.island.animation"
        static let animationPace = "settings.island.animation.pace"
        static let lightEnabled = "settings.island.light.enabled"
        static let lightStyle = "settings.island.light.style"
        static let lightColor = "settings.island.light.color"
        static let lightCustomColor = "settings.island.light.customColor"
        static let lightWidth = "settings.island.light.width"
        static let enabled = "settings.island.enabled"
        static let trigger = "settings.island.trigger"
        static let screen = "settings.island.screen"
        static let noNotch = "settings.island.noNotch"
        static let hoverHint = "settings.island.hoverHint"
        static let hoverDelay = "settings.island.hoverDelay"
        static let closeOnFocusLoss = "settings.island.closeOnFocusLoss"
        static let hotkey = "settings.island.hotkey"
        static let buttons = "settings.island.buttons"
        // v3: icons beside the camera again, with a Features tab.
        static let tabs = "settings.island.tabs.v3"
        static let fontSize = "settings.island.terminal.fontSize"
        static let scrollback = "settings.island.terminal.scrollback"
    }

    public static func load(from defaults: UserDefaults = LookoutProcess.sharedDefaults) -> IslandSettings {
        var settings = IslandSettings()
        func double(_ key: String) -> Double? { defaults.object(forKey: key) as? Double }
        func bool(_ key: String) -> Bool? { defaults.object(forKey: key) as? Bool }

        settings.notchWidth = double(Keys.width).map { $0.clamped(to: widthRange) }
        settings.notchHeight = double(Keys.height).map { $0.clamped(to: heightRange) }
        if let value = double(Keys.radius) { settings.bottomRadius = value.clamped(to: radiusRange) }
        if let value = defaults.string(forKey: Keys.color).flatMap(HexColor.init(hex:)) { settings.color = value }
        if let value = double(Keys.windowWidth) { settings.windowWidth = value.clamped(to: windowWidthRange) }
        if let value = double(Keys.windowHeight) { settings.windowHeight = value.clamped(to: windowHeightRange) }
        if let value = defaults.string(forKey: Keys.animation).flatMap(IslandAnimation.init(rawValue:)) {
            settings.openAnimation = value
        }
        if let value = double(Keys.animationPace) { settings.animationPace = value.clamped(to: animationPaceRange) }
        if let value = bool(Keys.lightEnabled) { settings.lightEnabled = value }
        if let value = defaults.string(forKey: Keys.lightStyle).flatMap(IslandLightStyle.init(rawValue:)) {
            settings.lightStyle = value
        }
        if let value = defaults.string(forKey: Keys.lightColor).flatMap(IslandLightColor.init(rawValue:)) {
            settings.lightColor = value
        }
        if let value = defaults.string(forKey: Keys.lightCustomColor).flatMap(HexColor.init(hex:)) {
            settings.lightCustomColor = value
        }
        if let value = double(Keys.lightWidth) { settings.lightWidth = value.clamped(to: lightWidthRange) }
        if let value = bool(Keys.enabled) { settings.isEnabled = value }
        if let value = defaults.string(forKey: Keys.trigger).flatMap(IslandTrigger.init(rawValue:)) {
            settings.trigger = value
        }
        if let value = defaults.string(forKey: Keys.screen).flatMap(IslandScreen.init(rawValue:)) {
            settings.screen = value
        }
        if let value = defaults.string(forKey: Keys.noNotch).flatMap(IslandNoNotch.init(rawValue:)) {
            settings.noNotch = value
        }
        if let value = bool(Keys.hoverHint) { settings.hoverHint = value }
        if let value = double(Keys.hoverDelay) { settings.hoverDelay = value.clamped(to: hoverDelayRange) }
        if let value = bool(Keys.closeOnFocusLoss) { settings.closeOnFocusLoss = value }
        if let value = bool(Keys.hotkey) { settings.hotkeyEnabled = value }
        if let data = defaults.data(forKey: Keys.buttons),
           let buttons = try? JSONDecoder().decode([IslandButton].self, from: data) {
            settings.buttons = Self.complete(buttons, defaults: IslandButton.defaults)
        }
        if let data = defaults.data(forKey: Keys.tabs),
           let tabs = try? JSONDecoder().decode([IslandTab].self, from: data) {
            settings.tabs = Self.complete(tabs, defaults: IslandTab.defaults)
            settings.limitTabs()
        }
        if let value = double(Keys.fontSize) { settings.terminalFontSize = value.clamped(to: fontSizeRange) }
        if let value = defaults.object(forKey: Keys.scrollback) as? Int, value > 0 {
            settings.terminalScrollback = value
        }
        return settings
    }

    public func save(to defaults: UserDefaults = LookoutProcess.sharedDefaults) {
        func set(_ value: Double?, _ key: String) {
            if let value { defaults.set(value, forKey: key) } else { defaults.removeObject(forKey: key) }
        }
        set(notchWidth, Keys.width)
        set(notchHeight, Keys.height)
        defaults.set(bottomRadius, forKey: Keys.radius)
        defaults.set(color.hex, forKey: Keys.color)
        defaults.set(windowWidth, forKey: Keys.windowWidth)
        defaults.set(windowHeight, forKey: Keys.windowHeight)
        defaults.set(openAnimation.rawValue, forKey: Keys.animation)
        defaults.set(animationPace, forKey: Keys.animationPace)
        defaults.set(lightEnabled, forKey: Keys.lightEnabled)
        defaults.set(lightStyle.rawValue, forKey: Keys.lightStyle)
        defaults.set(lightColor.rawValue, forKey: Keys.lightColor)
        defaults.set(lightCustomColor.hex, forKey: Keys.lightCustomColor)
        defaults.set(lightWidth, forKey: Keys.lightWidth)
        defaults.set(isEnabled, forKey: Keys.enabled)
        defaults.set(trigger.rawValue, forKey: Keys.trigger)
        defaults.set(screen.rawValue, forKey: Keys.screen)
        defaults.set(noNotch.rawValue, forKey: Keys.noNotch)
        defaults.set(hoverHint, forKey: Keys.hoverHint)
        defaults.set(hoverDelay, forKey: Keys.hoverDelay)
        defaults.set(closeOnFocusLoss, forKey: Keys.closeOnFocusLoss)
        defaults.set(hotkeyEnabled, forKey: Keys.hotkey)
        if let data = try? JSONEncoder().encode(buttons) {
            defaults.set(data, forKey: Keys.buttons)
        }
        if let data = try? JSONEncoder().encode(tabs) {
            defaults.set(data, forKey: Keys.tabs)
        }
        defaults.set(terminalFontSize, forKey: Keys.fontSize)
        defaults.set(terminalScrollback, forKey: Keys.scrollback)
    }

    /// Whether one more tab can be switched on: under the limit, with room on its side or
    /// on the other one.
    public var canShowAnotherTab: Bool {
        let shown = tabs.filter(\.isVisible)
        return shown.count < IslandTab.maxVisible
    }

    /// Switches a tab on or off. On goes to its own side when that side has room, the
    /// other side when it does not, and does nothing over the limit.
    public mutating func setTab(_ kind: IslandTabKind, visible: Bool) {
        guard let index = tabs.firstIndex(where: { $0.kind == kind }) else { return }
        guard visible else { tabs[index].isVisible = false; return }
        guard !tabs[index].isVisible, canShowAnotherTab else { return }
        let side = tabs[index].side
        if tabs.filter({ $0.isVisible && $0.side == side }).count >= IslandTab.maxPerSide {
            tabs[index].side = side == .left ? .right : .left
        }
        tabs[index].isVisible = true
    }

    /// Keeps the shown tabs within the limits, switching off the last ones over them.
    mutating func limitTabs() {
        var total = 0
        var perSide: [IslandSide: Int] = [:]
        for index in tabs.indices where tabs[index].isVisible {
            let side = tabs[index].side
            if total < IslandTab.maxVisible, perSide[side, default: 0] < IslandTab.maxPerSide {
                total += 1
                perSide[side, default: 0] += 1
            } else {
                tabs[index].isVisible = false
            }
        }
    }

    /// The tabs that show, in order.
    public var visibleTabs: [IslandTabKind] { tabs.filter(\.isVisible).map(\.kind) }

    /// The buttons that show, in order.
    public var visibleButtons: [IslandButtonKind] { buttons.filter(\.isVisible).map(\.kind) }

    /// Keeps the saved order, drops duplicates, and appends kinds added in a later version.
    static func complete<Item: Identifiable>(_ items: [Item], defaults: [Item]) -> [Item] {
        var seen = Set<Item.ID>()
        var result = items.filter { seen.insert($0.id).inserted }
        for item in defaults where !seen.contains(item.id) {
            result.append(item)
        }
        return result
    }
}

extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self {
        min(max(self, range.lowerBound), range.upperBound)
    }
}

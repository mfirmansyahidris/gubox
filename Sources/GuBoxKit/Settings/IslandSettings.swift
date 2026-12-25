import Foundation

/// How the island opens and closes.
public enum IslandAnimation: String, CaseIterable, Identifiable, Sendable {
    /// The notch widens, then drops down with a spring.
    case grow
    /// The island grows out of the notch's shape (or a small half circle) with a spring.
    case zoom
    /// The island only fades in: for Reduce Motion, never offered as a choice.
    case fade

    public var id: String { rawValue }

    /// The animations to pick from.
    public static let choices: [IslandAnimation] = [.grow, .zoom]

    public var title: String {
        switch self {
        case .grow: L10n.Island.animationGrow
        case .zoom: L10n.Island.animationZoom
        case .fade: L10n.Island.animationFade
        }
    }
}

/// The shape Zoom grows out of and shrinks back into.
public enum IslandZoomStart: String, CaseIterable, Identifiable, Sendable {
    /// The notch's own shape.
    case notch
    /// A small half circle under the top edge.
    case dot

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .notch: L10n.Island.zoomStartNotch
        case .dot: L10n.Island.zoomStartDot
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

/// What the file shelf does with a file dropped on it.
public enum IslandShelfMode: String, CaseIterable, Identifiable, Sendable {
    /// The file stays where it is; the shelf points to it.
    case keep
    /// A copy goes on the shelf; the file stays where it is.
    case copy
    /// The file itself goes on the shelf, out of where it was.
    case move

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .keep: L10n.Island.shelfKeep
        case .copy: L10n.Island.shelfCopy
        case .move: L10n.Island.shelfMove
        }
    }

    public var caption: String {
        switch self {
        case .keep: L10n.Island.shelfKeepCaption
        case .copy: L10n.Island.shelfCopyCaption
        case .move: L10n.Island.shelfMoveCaption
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
    case calendar, reminders, automation, desktopFolder, camera

    public var title: String {
        switch self {
        case .calendar: L10n.Island.permissionCalendar
        case .reminders: L10n.Island.permissionReminders
        case .automation: L10n.Island.permissionAutomation
        case .desktopFolder: L10n.Island.permissionDesktop
        case .camera: L10n.Island.permissionCamera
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

/// A feature of the island. Each shows as an icon: a tab beside the camera, a round
/// button inside the Features tab, or switched off.
public enum IslandTabKind: String, CaseIterable, Identifiable, Codable, Sendable {
    case terminal, note, shelf, snippets, features
    case keepAwake, timer, stopwatch, clock, present, keyboardLock, recorder
    case clipboard, screenshots, agenda, reminders, nowPlaying, mirror

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .terminal: L10n.Island.tabTerminal
        case .features: L10n.Island.tabFeatures
        case .shelf: L10n.Island.tabShelf
        case .note: L10n.Island.tabNote
        case .clipboard: L10n.Island.tabClipboard
        case .snippets: L10n.Island.tabSnippets
        case .screenshots: L10n.Island.tabScreenshots
        case .agenda: L10n.Island.tabAgenda
        case .reminders: L10n.Island.tabReminders
        case .nowPlaying: L10n.Island.tabNowPlaying
        case .mirror: L10n.Island.tabMirror
        case .keepAwake: L10n.Island.buttonKeepAwake
        case .timer: L10n.Island.buttonTimer
        case .stopwatch: L10n.Island.buttonStopwatch
        case .clock: L10n.Island.buttonClock
        case .present: L10n.Present.title
        case .keyboardLock: L10n.Island.buttonKeyboardLock
        case .recorder: L10n.Recorder.title
        }
    }

    public var caption: String {
        switch self {
        case .terminal: L10n.Island.tabTerminalCaption
        case .features: L10n.Island.tabFeaturesCaption
        case .shelf: L10n.Island.tabShelfCaption
        case .note: L10n.Island.tabNoteCaption
        case .clipboard: L10n.Island.tabClipboardCaption
        case .snippets: L10n.Island.tabSnippetsCaption
        case .screenshots: L10n.Island.tabScreenshotsCaption
        case .agenda: L10n.Island.tabAgendaCaption
        case .reminders: L10n.Island.tabRemindersCaption
        case .nowPlaying: L10n.Island.tabNowPlayingCaption
        case .mirror: L10n.Island.tabMirrorCaption
        case .keepAwake: L10n.Island.buttonKeepAwakeCaption
        case .timer: L10n.Island.buttonTimerCaption
        case .stopwatch: L10n.Island.buttonStopwatchCaption
        case .clock: L10n.Island.buttonClockCaption
        case .present: L10n.Present.caption
        case .keyboardLock: L10n.Island.buttonKeyboardLockCaption
        case .recorder: L10n.Recorder.caption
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
        case .snippets: "text.quote"
        case .screenshots: "camera.viewfinder"
        case .agenda: "calendar"
        case .reminders: "checklist"
        case .nowPlaying: "music.note"
        case .mirror: "web.camera"
        case .keepAwake: "cup.and.saucer"
        case .timer: "timer"
        case .stopwatch: "stopwatch"
        case .clock: "alarm"
        case .present: "pencil.and.outline"
        case .keyboardLock: "keyboard"
        case .recorder: "record.circle"
        }
    }

    /// What macOS asks before the feature can show anything, if anything.
    public var permission: IslandPermission? {
        switch self {
        case .screenshots: .desktopFolder
        case .agenda: .calendar
        case .reminders: .reminders
        case .nowPlaying: .automation
        case .mirror: .camera
        default: nil
        }
    }

    /// A quick action with a few controls (or one: the clock opens the Clock app, and
    /// presenting closes the panel and puts its tools beside the notch).
    public var isAction: Bool { [.keepAwake, .timer, .stopwatch, .clock, .present, .keyboardLock, .recorder].contains(self) }

    /// A tab the island opens on when nothing new happened elsewhere: the terminal or
    /// Features, whichever was picked last.
    public var isHome: Bool { self == .terminal || self == .features }
}

/// Where a feature is: a tab on either side of the camera, inside the Features tab, or off.
public enum IslandPlace: String, CaseIterable, Codable, Sendable {
    case left, right, features, off

    public var side: IslandSide? {
        switch self {
        case .left: .left
        case .right: .right
        case .features, .off: nil
        }
    }
}

public struct IslandItem: Equatable, Identifiable, Codable, Sendable {
    public var kind: IslandTabKind
    public var place: IslandPlace

    public var id: IslandTabKind { kind }

    public init(kind: IslandTabKind, place: IslandPlace) {
        self.kind = kind
        self.place = place
    }

    /// At most this many tabs (the Features tab included), and at most `maxPerSide` on
    /// one side of the camera, so the icons fit beside it even in the narrowest window.
    public static let maxTabs = 6
    public static let maxPerSide = 4

    /// Work tabs on the left, snippets and Features on the right, the quick
    /// actions inside Features. The rest start off: those that need a permission, the
    /// clock, and clipboard history (macOS Tahoe has its own).
    public static let defaults: [IslandItem] = IslandTabKind.allCases.map { kind in
        let place: IslandPlace = switch kind {
        case .terminal, .note, .shelf: .left
        case .snippets, .features: .right
        case .keepAwake, .timer, .stopwatch, .present, .keyboardLock, .recorder: .features
        default: .off
        }
        return IslandItem(kind: kind, place: place)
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
    /// Where the notch is along the top of the screen: 0 is the middle, -1 the left end and 1
    /// the right end.
    public var position: Double = 0
    /// The open island's width, and the height of its window below the tab icons.
    public var windowWidth: Double = 760
    public var windowHeight: Double = 270

    // Animation and light.
    public var openAnimation: IslandAnimation = .zoom
    public var zoomStart: IslandZoomStart = .notch
    /// How long opening, closing and the light take, against the default: 0.5 twice as
    /// fast, 2 twice as slow.
    public var animationPace: Double = 1
    public var lightEnabled = true
    /// The top corners curve outwards into the screen's edge, as the notch's do.
    public var curvedTop = true
    public var lightStyle: IslandLightStyle = .split
    public var lightColor: IslandLightColor = .white
    public var lightCustomColor: HexColor = HexColor(hex: "#0A84FF")!
    public var lightWidth: Double = 1

    // Behaviour.
    /// Off: the notch does nothing at all; nothing opens the island.
    public var isEnabled = true
    public var trigger: IslandTrigger = .hover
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
    /// Every feature and where it is, in order within each place.
    public var items: [IslandItem] = IslandItem.defaults
    public var terminalFontSize: Double = 12
    public var terminalScrollback: Int = 5000
    /// Round buttons in one row of the Features tab.
    public var featuresColumns: Int = 8
    public var shelfMode: IslandShelfMode = .keep
    /// The times, in minutes, keep awake and the timer offer.
    public var keepAwakeMinutes: [Int] = IslandSettings.defaultKeepAwakeMinutes
    /// Keep awake's icon blinks beside the notch below this many seconds left; 0 is never.
    public var keepAwakeWarning = 60
    public static let keepAwakeWarnings = [0, 60, 120, 300]
    /// Battery, heat, CPU, memory and disk alerts on the notch.
    public var alerts = NotchAlertSettings()
    /// The times, in seconds, the timer offers.
    public var timerSeconds: [Int] = IslandSettings.defaultTimerSeconds
    /// The camera Mirror shows, by its unique ID; empty for the Mac's own camera.
    public var mirrorCamera: String = ""

    public init() {}

    public static let widthRange: ClosedRange<Double> = 120...400
    public static let heightRange: ClosedRange<Double> = 24...60
    public static let positionRange: ClosedRange<Double> = -1...1
    public static let windowWidthRange: ClosedRange<Double> = 520...1200
    public static let windowHeightRange: ClosedRange<Double> = 160...600
    public static let animationPaceRange: ClosedRange<Double> = 0.5...3
    public static let featuresColumnsRange: ClosedRange<Int> = 3...10
    public static let defaultKeepAwakeMinutes = [15, 30, 60, 120]
    public static let defaultTimerSeconds = [30, 60, 300, 600, 900, 1500, 1800, 2700, 3600]
    /// Short on purpose: the keyboard always comes back soon.
    public static let keyboardLockSeconds = [30, 60, 120, 300]
    public static let secondChoiceRange: ClosedRange<Int> = 5...86_400
    public static let minuteChoiceRange: ClosedRange<Int> = 1...1440
    public static let maxMinuteChoices = 10

    /// Times as kept: in range, each once, shortest first, at most `maxMinuteChoices`.
    public static func tidyMinutes(_ minutes: [Int]) -> [Int] {
        Array(Set(minutes.filter { minuteChoiceRange.contains($0) }).sorted().prefix(maxMinuteChoices))
    }

    /// The timer's times as kept: as `tidyMinutes`, in seconds.
    public static func tidySeconds(_ seconds: [Int]) -> [Int] {
        Array(Set(seconds.filter { secondChoiceRange.contains($0) }).sorted().prefix(maxMinuteChoices))
    }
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
        static let position = "settings.island.position"
        static let windowWidth = "settings.island.window.width"
        static let windowHeight = "settings.island.window.height"
        static let animation = "settings.island.animation"
        static let zoomStart = "settings.island.animation.zoomStart"
        static let animationPace = "settings.island.animation.pace"
        static let featuresColumns = "settings.island.features.columns"
        static let shelfMode = "settings.island.shelf.mode"
        static let keepAwakeMinutes = "settings.island.keepAwake.minutes"
        static let keepAwakeWarning = "settings.island.keepAwake.warning"
        static let alerts = "settings.island.alerts"
        static let timerSeconds = "settings.island.timer.seconds"
        /// Before seconds: the timer's times in minutes.
        static let timerMinutes = "settings.island.timer.minutes"
        static let mirrorCamera = "settings.island.mirror.camera"
        static let lightEnabled = "settings.island.light.enabled"
        static let curvedTop = "settings.island.curvedTop"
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
        static let items = "settings.island.items.v4"
        static let buttons = "settings.island.buttons"
        // v3: icons beside the camera again, with a Features tab.
        static let tabs = "settings.island.tabs.v3"
        static let fontSize = "settings.island.terminal.fontSize"
        static let scrollback = "settings.island.terminal.scrollback"
    }

    public static func load(from defaults: UserDefaults = GuBoxProcess.sharedDefaults) -> IslandSettings {
        var settings = IslandSettings()
        func double(_ key: String) -> Double? { defaults.object(forKey: key) as? Double }
        func bool(_ key: String) -> Bool? { defaults.object(forKey: key) as? Bool }

        settings.notchWidth = double(Keys.width).map { $0.clamped(to: widthRange) }
        settings.notchHeight = double(Keys.height).map { $0.clamped(to: heightRange) }
        if let value = double(Keys.radius) { settings.bottomRadius = value.clamped(to: radiusRange) }
        if let value = defaults.string(forKey: Keys.color).flatMap(HexColor.init(hex:)) { settings.color = value }
        if let value = double(Keys.position) { settings.position = value.clamped(to: positionRange) }
        if let value = double(Keys.windowWidth) { settings.windowWidth = value.clamped(to: windowWidthRange) }
        if let value = double(Keys.windowHeight) { settings.windowHeight = value.clamped(to: windowHeightRange) }
        // One no longer offered (slide, fade) leaves the default.
        if let value = defaults.string(forKey: Keys.animation).flatMap(IslandAnimation.init(rawValue:)),
           IslandAnimation.choices.contains(value) {
            settings.openAnimation = value
        }
        if let value = defaults.string(forKey: Keys.zoomStart).flatMap(IslandZoomStart.init(rawValue:)) {
            settings.zoomStart = value
        }
        if let value = double(Keys.animationPace) { settings.animationPace = value.clamped(to: animationPaceRange) }
        if let value = bool(Keys.lightEnabled) { settings.lightEnabled = value }
        if let value = bool(Keys.curvedTop) { settings.curvedTop = value }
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
        if let data = defaults.data(forKey: Keys.items), let items = Self.savedItems(data) {
            settings.items = Self.complete(items, defaults: IslandItem.defaults)
        } else if let items = Self.legacyItems(defaults) {
            settings.items = items
        }
        settings.limitItems()
        if let value = double(Keys.fontSize) { settings.terminalFontSize = value.clamped(to: fontSizeRange) }
        if let value = defaults.object(forKey: Keys.scrollback) as? Int, value > 0 {
            settings.terminalScrollback = value
        }
        if let value = defaults.object(forKey: Keys.featuresColumns) as? Int {
            settings.featuresColumns = value.clamped(to: featuresColumnsRange)
        }
        if let value = defaults.string(forKey: Keys.shelfMode).flatMap(IslandShelfMode.init(rawValue:)) {
            settings.shelfMode = value
        }
        if let data = defaults.data(forKey: Keys.alerts),
           let value = try? JSONDecoder().decode(NotchAlertSettings.self, from: data) {
            settings.alerts = value.tidied()
        }
        if let value = defaults.array(forKey: Keys.keepAwakeMinutes) as? [Int], !tidyMinutes(value).isEmpty {
            settings.keepAwakeMinutes = tidyMinutes(value)
        }
        if let value = defaults.object(forKey: Keys.keepAwakeWarning) as? Int, keepAwakeWarnings.contains(value) {
            settings.keepAwakeWarning = value
        }
        if let value = defaults.array(forKey: Keys.timerSeconds) as? [Int], !tidySeconds(value).isEmpty {
            settings.timerSeconds = tidySeconds(value)
        } else if let value = defaults.array(forKey: Keys.timerMinutes) as? [Int], !tidyMinutes(value).isEmpty {
            settings.timerSeconds = tidySeconds(tidyMinutes(value).map { $0 * 60 })
        }
        if let value = defaults.string(forKey: Keys.mirrorCamera) { settings.mirrorCamera = value }
        return settings
    }

    /// The camera picked in the island itself: saved, and the dashboard told.
    public static func saveMirrorCamera(_ id: String, to defaults: UserDefaults = GuBoxProcess.sharedDefaults) {
        defaults.set(id, forKey: Keys.mirrorCamera)
        GuBoxMessage.settingsChanged.post()
    }

    public func save(to defaults: UserDefaults = GuBoxProcess.sharedDefaults) {
        func set(_ value: Double?, _ key: String) {
            if let value { defaults.set(value, forKey: key) } else { defaults.removeObject(forKey: key) }
        }
        set(notchWidth, Keys.width)
        set(notchHeight, Keys.height)
        defaults.set(bottomRadius, forKey: Keys.radius)
        defaults.set(color.hex, forKey: Keys.color)
        defaults.set(position, forKey: Keys.position)
        defaults.set(windowWidth, forKey: Keys.windowWidth)
        defaults.set(windowHeight, forKey: Keys.windowHeight)
        defaults.set(openAnimation.rawValue, forKey: Keys.animation)
        defaults.set(zoomStart.rawValue, forKey: Keys.zoomStart)
        defaults.set(animationPace, forKey: Keys.animationPace)
        defaults.set(lightEnabled, forKey: Keys.lightEnabled)
        defaults.set(curvedTop, forKey: Keys.curvedTop)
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
        if let data = try? JSONEncoder().encode(items) {
            defaults.set(data, forKey: Keys.items)
        }
        defaults.set(terminalFontSize, forKey: Keys.fontSize)
        defaults.set(terminalScrollback, forKey: Keys.scrollback)
        defaults.set(featuresColumns, forKey: Keys.featuresColumns)
        defaults.set(shelfMode.rawValue, forKey: Keys.shelfMode)
        defaults.set(keepAwakeMinutes, forKey: Keys.keepAwakeMinutes)
        defaults.set(keepAwakeWarning, forKey: Keys.keepAwakeWarning)
        if let data = try? JSONEncoder().encode(alerts) { defaults.set(data, forKey: Keys.alerts) }
        defaults.set(timerSeconds, forKey: Keys.timerSeconds)
        defaults.set(mirrorCamera, forKey: Keys.mirrorCamera)
    }

    /// The features in `place`, in order.
    public func kinds(in place: IslandPlace) -> [IslandTabKind] {
        items.filter { $0.place == place }.map(\.kind)
    }

    public func place(of kind: IslandTabKind) -> IslandPlace {
        items.first { $0.kind == kind }?.place ?? .off
    }

    /// The tabs beside the camera in icon order: the left side, then the right.
    public var visibleTabs: [IslandTabKind] { kinds(in: .left) + kinds(in: .right) }

    /// What the Features tab holds, when it is in the island.
    public var featureKinds: [IslandTabKind] {
        visibleTabs.contains(.features) ? kinds(in: .features) : []
    }

    /// Whether the feature can be used: a tab, or inside a Features tab that is shown.
    public func isActive(_ kind: IslandTabKind) -> Bool {
        visibleTabs.contains(kind) || featureKinds.contains(kind)
    }

    /// Whether `kind` can go to `place`: Features holds everything but itself, and only
    /// while it is in the island; a side takes it while the tab limits allow.
    public func canMove(_ kind: IslandTabKind, to place: IslandPlace) -> Bool {
        let from = self.place(of: kind)
        switch place {
        case .off:
            return true
        case .features:
            return kind != .features && visibleTabs.contains(.features)
        case .left, .right:
            if from == place { return true }
            if kinds(in: place).count >= IslandItem.maxPerSide { return false }
            return from.side != nil || visibleTabs.count < IslandItem.maxTabs
        }
    }

    /// Moves `kind` to `place`, before `target` or after the last feature there. Does
    /// nothing when it cannot go there. Taking Features out of the island switches off
    /// what it holds.
    public mutating func move(_ kind: IslandTabKind, to place: IslandPlace, before target: IslandTabKind? = nil) {
        guard canMove(kind, to: place), kind != target,
              let from = items.firstIndex(where: { $0.kind == kind }) else { return }
        var item = items.remove(at: from)
        item.place = place
        if let target, let index = items.firstIndex(where: { $0.kind == target && $0.place == place }) {
            items.insert(item, at: index)
        } else if let last = items.lastIndex(where: { $0.place == place }) {
            items.insert(item, at: last + 1)
        } else {
            items.append(item)
        }
        if kind == .features, place.side == nil {
            for index in items.indices where items[index].place == .features { items[index].place = .off }
        }
    }

    /// Keeps the features within the rules, switching off the last ones over a limit.
    mutating func limitItems() {
        var total = 0
        var perSide: [IslandSide: Int] = [:]
        for index in items.indices {
            if items[index].kind == .features, items[index].place == .features { items[index].place = .off }
            guard let side = items[index].place.side else { continue }
            if total < IslandItem.maxTabs, perSide[side, default: 0] < IslandItem.maxPerSide {
                total += 1
                perSide[side, default: 0] += 1
            } else {
                items[index].place = .off
            }
        }
    }

    /// Saved places, skipping features that no longer exist. The launcher became part of
    /// the shelf: when the shelf was off and the launcher shown, the shelf takes its place.
    static func savedItems(_ data: Data) -> [IslandItem]? {
        struct Saved: Decodable { var kind: String; var place: IslandPlace }
        guard let saved = try? JSONDecoder().decode([Saved].self, from: data) else { return nil }
        let launcher = saved.first { $0.kind == "launcher" }?.place
        var items = saved.compactMap { item in IslandTabKind(rawValue: item.kind).map { IslandItem(kind: $0, place: item.place) } }
        if let launcher, launcher != .off, let shelf = items.firstIndex(where: { $0.kind == .shelf }), items[shelf].place == .off,
           let at = saved.firstIndex(where: { $0.kind == "launcher" }) {
            let moved = items.remove(at: shelf)
            // Where the launcher was, among the features still there.
            let position = saved[..<at].filter { $0.kind != "shelf" && IslandTabKind(rawValue: $0.kind) != nil }.count
            items.insert(IslandItem(kind: moved.kind, place: launcher), at: position)
        }
        return items
    }

    /// The places from before features became one list: the tabs (shown or not, on
    /// which side) and the round buttons of the Features tab.
    private static func legacyItems(_ defaults: UserDefaults) -> [IslandItem]? {
        struct Tab: Decodable { var kind: String; var side: String; var isVisible: Bool }
        struct Button: Decodable { var kind: String; var isVisible: Bool }
        let tabs = defaults.data(forKey: Keys.tabs).flatMap { try? JSONDecoder().decode([Tab].self, from: $0) }
        let buttons = defaults.data(forKey: Keys.buttons).flatMap { try? JSONDecoder().decode([Button].self, from: $0) }
        guard tabs != nil || buttons != nil else { return nil }
        var items: [IslandItem] = []
        for tab in tabs ?? [] {
            guard let kind = IslandTabKind(rawValue: tab.kind) else { continue }
            items.append(IslandItem(kind: kind, place: tab.isVisible ? (tab.side == "left" ? .left : .right) : .off))
        }
        for button in buttons ?? [] {
            guard let kind = IslandTabKind(rawValue: button.kind) else { continue }
            items.append(IslandItem(kind: kind, place: button.isVisible ? .features : .off))
        }
        return complete(items, defaults: IslandItem.defaults)
    }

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

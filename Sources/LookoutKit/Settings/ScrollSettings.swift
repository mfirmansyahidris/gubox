import Foundation

/// Which way content moves when you scroll down.
public enum ScrollDirection: String, CaseIterable, Identifiable, Sendable {
    /// Content follows your fingers (the macOS default).
    case natural
    /// Content moves the other way, as on most mice outside macOS.
    case standard

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .natural: L10n.Scroll.natural
        case .standard: L10n.Scroll.standard
        }
    }
}

/// The Scroll feature's settings, read by its helper and edited in the dashboard.
public struct ScrollSettings: Equatable, Sendable {
    public var mouse: ScrollDirection = .standard
    public var trackpad: ScrollDirection = .natural
    /// Reverse sideways scrolling along with vertical scrolling.
    public var reverseHorizontal = false

    public init() {}

    private enum Keys {
        static let mouse = "settings.scroll.mouse"
        static let trackpad = "settings.scroll.trackpad"
        static let reverseHorizontal = "settings.scroll.reverseHorizontal"
    }

    public static func load(from defaults: UserDefaults = LookoutProcess.sharedDefaults) -> ScrollSettings {
        var settings = ScrollSettings()
        if let value = defaults.string(forKey: Keys.mouse).flatMap(ScrollDirection.init(rawValue:)) {
            settings.mouse = value
        }
        if let value = defaults.string(forKey: Keys.trackpad).flatMap(ScrollDirection.init(rawValue:)) {
            settings.trackpad = value
        }
        settings.reverseHorizontal = defaults.bool(forKey: Keys.reverseHorizontal)
        return settings
    }

    public func save(to defaults: UserDefaults = LookoutProcess.sharedDefaults) {
        defaults.set(mouse.rawValue, forKey: Keys.mouse)
        defaults.set(trackpad.rawValue, forKey: Keys.trackpad)
        defaults.set(reverseHorizontal, forKey: Keys.reverseHorizontal)
    }
}

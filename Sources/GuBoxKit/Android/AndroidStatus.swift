import Foundation

/// What the dashboard asks the Android helper to do, sent with `GuBoxMessage.androidCommand`.
public enum AndroidCommand: String, Sendable {
    /// Takes the phone out of Finder until it is plugged in again.
    case eject
    /// Tries once more to open a phone that another app used.
    case retry
    /// Reads how full the phone is again.
    case refresh
    /// Reads the `AndroidPair` again.
    case pair
    /// Reads the `AndroidOutbox` again.
    case outbox

    public func send() { GuBoxMessage.androidCommand.post(section: rawValue, to: GuBoxProcess.androidID) }
}

/// What the Android helper last reported, kept in the shared settings.
public struct AndroidStatus: Codable, Equatable, Sendable {
    public enum Phone: String, Codable, Sendable {
        case none
        /// Locked, or its USB mode is charging only.
        case locked
        case ready
        /// Another app on this Mac uses it.
        case inUse
    }

    public var phone = Phone.none
    public var name = ""
    public var total: UInt64 = 0
    public var free: UInt64 = 0
    /// Where it is in Finder.
    public var place: String?
    /// It stayed in Finder because a file on it is open.
    public var ejectFailed = false
    /// macOS could not show it in Finder.
    public var mountFailed = false

    public init() {}

    static let key = "android.status"

    public static func load(from defaults: UserDefaults = GuBoxProcess.sharedDefaults) -> AndroidStatus {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(AndroidStatus.self, from: $0) } ?? AndroidStatus()
    }

    /// Called from the helper.
    public func report(to defaults: UserDefaults = GuBoxProcess.sharedDefaults) {
        defaults.set(try? JSONEncoder().encode(self), forKey: Self.key)
        GuBoxMessage.androidStatusChanged.post()
    }
}

/// The Android feature's one setting, read by its helper and edited in the dashboard.
public enum AndroidSettings {
    private static let key = "settings.android.showsInFinder"

    public static func showsInFinder(in defaults: UserDefaults = GuBoxProcess.sharedDefaults) -> Bool {
        defaults.object(forKey: key) as? Bool ?? true
    }

    public static func setShowsInFinder(_ shows: Bool, in defaults: UserDefaults = GuBoxProcess.sharedDefaults) {
        defaults.set(shows, forKey: key)
    }
}

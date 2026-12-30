import Foundation

/// Files that Finder copied to the phone but that never arrived. macOS tells no app when that
/// happens on a drive like this one, so guBOX keeps them and says so itself.
public struct AndroidUnsent: Codable, Equatable, Sendable {
    public enum Reason: String, Codable, Sendable {
        case full
        case disconnected
        case refused
    }

    /// How many were kept on this Mac.
    public private(set) var kept = 0
    /// How many there was no room for on this Mac either.
    public private(set) var lost = 0
    /// The last one, and why.
    public private(set) var name = ""
    public private(set) var reason = Reason.refused
    /// Where the kept ones are.
    public private(set) var folder: String?

    public static let folderName = "Not copied to phone"

    public init() {}

    public var count: Int { kept + lost }

    public mutating func add(_ name: String, _ reason: Reason, folder: String?) {
        self.name = name
        self.reason = reason
        if let folder { self.folder = folder; kept += 1 } else { lost += 1 }
    }

    // MARK: - Words

    /// For the Notch, which has room for little.
    public var short: String {
        if lost == 0 { return kept == 1 ? L10n.Android.keptOne(name) : L10n.Android.keptMany(kept) }
        return count == 1 ? L10n.Android.lostOne(name) : L10n.Android.lostMany(lost)
    }

    public var title: String { count == 1 ? L10n.Android.unsentOne(name) : L10n.Android.unsentMany(count) }

    public var detail: String {
        let why = switch reason {
        case .full: L10n.Android.unsentFull
        case .disconnected: L10n.Android.unsentDisconnected
        case .refused: L10n.Android.unsentRefused
        }
        let place = if lost > 0 { L10n.Android.lostDetail(lost) } else if kept == 1 { L10n.Android.keptDetailOne } else { L10n.Android.keptDetailMany }
        return why + " " + place
    }

    /// For the page: where to look.
    public var placeDetail: String {
        guard lost == 0, let folder else { return detail }
        let isInDownloads = URL(fileURLWithPath: folder).deletingLastPathComponent().lastPathComponent == "Downloads"
        return isInDownloads ? L10n.Android.keptInDownloads(Self.folderName) : L10n.Android.keptInHome(Self.folderName)
    }

    // MARK: - Until the user dismisses it

    private static let key = "android.unsent"

    public static func load(from defaults: UserDefaults = GuBoxProcess.sharedDefaults) -> AndroidUnsent {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(AndroidUnsent.self, from: $0) } ?? AndroidUnsent()
    }

    public func save(to defaults: UserDefaults = GuBoxProcess.sharedDefaults) {
        defaults.set(try? JSONEncoder().encode(self), forKey: Self.key)
    }

    /// Hides it on the page. The files stay.
    public static func dismiss(in defaults: UserDefaults = GuBoxProcess.sharedDefaults) { defaults.removeObject(forKey: key) }
}

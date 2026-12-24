import Foundation

/// Reads names such as "com.google.Chrome".
enum BundleID {
    private static let firstParts: Set<String> = [
        "com", "org", "net", "dev", "app", "edu", "info", "pro", "xyz", "tech", "cloud", "software", "studio", "codes"
    ]
    /// Many makers share these, so the next part tells them apart.
    private static let hosts: Set<String> = ["io.github", "com.github", "io.gitlab", "com.gitlab", "net.sourceforge"]
    /// Parts inside many apps, saved under a name of their own.
    private static let shared = ["com.breakpad.", "com.crashlytics.", "com.firebase.", "com.google.gmp.", "io.sentry."]

    static func isValid(_ name: String) -> Bool {
        let parts = name.lowercased().split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count >= 3, !parts.contains(""), !name.contains(" ") else { return false }
        return firstParts.contains(String(parts[0])) || (parts[0].count == 2 && parts[0].allSatisfy(\.isLetter))
    }

    /// macOS's own folders that do not have an ID. An app may have the same name.
    private static let macOSFolders: Set<String> = [
        "addressbook", "animoji", "app store", "apple", "assistant", "assistants", "automator", "baseband", "byhost", "calendar", "calendars",
        "callhistorydb", "callhistorytransactions", "clouddocs", "cloudkit", "configurationprofiles", "contacts", "contactsd",
        "controlcenter", "coresimulator", "crashreporter", "default.store", "diagnosticreports", "differentialprivacy", "diskimages", "dock",
        "facetime", "familycircle", "familycircled", "fileprovider", "gamekit", "geoservices", "homeenergyd", "icdd", "icloud",
        "icloudmailagent", "identityservicesd", "instruments", "keychains", "knowledge", "locationaccessstored", "mail", "maps",
        "messages", "mobilesync", "music", "networkserviceproxy", "notes", "passkit", "photos", "podcasts", "preview",
        "privacypreservingmeasurement", "quick look", "reminders", "safari", "sesstorage", "siritts", "sirittsservice", "spotlight",
        "stickersd", "stocks", "syncservices", "temporaryitems", "tipsd", "trustd", "tv", "videosubscriptionsd", "voicememos",
        "weather", "xcode"
    ]

    static func isApple(_ name: String) -> Bool {
        let name = name.lowercased()
        return name == "com.apple" || name.hasPrefix("com.apple.") || macOSFolders.contains(name)
    }

    static func isShared(_ id: String) -> Bool {
        shared.contains { id.lowercased().hasPrefix($0) }
    }

    /// "com.google" of "com.google.Chrome".
    static func maker(_ id: String) -> String {
        let parts = id.lowercased().split(separator: ".")
        let two = parts.prefix(2).joined(separator: ".")
        return hosts.contains(two) ? parts.prefix(3).joined(separator: ".") : two
    }

    /// "google" of "com.google.Chrome".
    static func makerName(_ id: String) -> String {
        maker(id).split(separator: ".").last.map(String.init) ?? id
    }

    /// Parts that say nothing about which app it is.
    static let vague: Set<String> = ["app", "application", "client", "desktop", "electron", "mac", "macos", "osx"]

    /// The part that names the app: "Warp-Stable" of "dev.warp.Warp-Stable", and "slack" of
    /// "com.slack.mac".
    static func appName(_ id: String) -> String {
        let parts = id.split(separator: ".").dropFirst().map(String.init)
        let name = parts.last { !vague.contains($0.lowercased()) } ?? parts.last ?? id
        return name.prefix(1).uppercased() + name.dropFirst()
    }

    /// Letters and digits only, so "Docker Desktop" and "docker-desktop" are the same.
    static func plain(_ name: String) -> String {
        name.lowercased().filter { $0.isLetter || $0.isNumber }
    }
}

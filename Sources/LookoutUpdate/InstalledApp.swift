import Foundation

/// A Lookout app on disk. Its Info.plist is read directly: `Bundle` caches what it read
/// before an update.
public struct InstalledApp: Equatable, Sendable {
    public let url: URL
    public let bundleID: String
    public let version: AppVersion

    public init?(url: URL) {
        let plist = url.appendingPathComponent("Contents/Info.plist")
        guard let data = try? Data(contentsOf: plist),
              let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let bundleID = info["CFBundleIdentifier"] as? String,
              let version = (info["CFBundleShortVersionString"] as? String).flatMap(AppVersion.init)
        else { return nil }
        self.url = url
        self.bundleID = bundleID
        self.version = version
    }
}

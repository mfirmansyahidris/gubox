import AppKit
import ApplicationServices

/// The Accessibility permission of a feature app. macOS grants it per app, so only the
/// feature's own helper can check or request it; it reports the result here for the
/// dashboard, which asks it to request access with `GuBoxMessage.requestAccessibility`.
public enum FeaturePermission {
    private static func key(_ feature: GuBoxFeature) -> String { "permission.\(feature.rawValue).accessibility" }

    /// What the helper last reported, or nil before it ever ran.
    public static func isTrusted(_ feature: GuBoxFeature) -> Bool? {
        GuBoxProcess.sharedDefaults.object(forKey: key(feature)) as? Bool
    }

    /// Called from the helper: records whether this app has Accessibility access.
    public static func report(_ trusted: Bool, for feature: GuBoxFeature) {
        let defaults = GuBoxProcess.sharedDefaults
        guard defaults.object(forKey: key(feature)) as? Bool != trusted else { return }
        defaults.set(trusted, forKey: key(feature))
        GuBoxMessage.permissionChanged.post()
    }

    /// Called from the helper: shows macOS's own prompt, which offers to open System
    /// Settings with this app listed.
    @MainActor
    public static func requestAccessibility() -> Bool {
        AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
    }

    /// System Settings → Privacy & Security → Accessibility.
    public static let accessibilitySettingsURL = URL(
        string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
    )!
}

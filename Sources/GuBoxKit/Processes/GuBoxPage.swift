import Foundation

/// A feature that is a page of the dashboard, with no app of its own. Like the others, it is
/// there once the user has added it.
public enum GuBoxPage: String, CaseIterable, Sendable {
    case network, cleaner, agent

    private var addedKey: String { "feature.\(rawValue).added" }

    public func isAdded(in defaults: UserDefaults = GuBoxProcess.sharedDefaults) -> Bool { defaults.bool(forKey: addedKey) }
    public func setAdded(_ isAdded: Bool, in defaults: UserDefaults = GuBoxProcess.sharedDefaults) { defaults.set(isAdded, forKey: addedKey) }
}

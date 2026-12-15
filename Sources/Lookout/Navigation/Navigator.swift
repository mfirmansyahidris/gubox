import LookoutKit
import Observation

/// Selected dashboard section, shared so the menu bar panel can open a specific page.
@MainActor
@Observable
final class Navigator {
    var selection: AppSection? = .home
}

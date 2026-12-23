import GuBoxCore
import Observation

/// What each app is using, for the top apps cards. Read only while they are visible.
@MainActor
@Observable
final class TopApps {
    /// Nil until there are two reads to compare.
    private(set) var apps: [AppUsage]?
    @ObservationIgnored private let reader = AppUsageReader()

    /// Reads again every 5 seconds until the task is cancelled.
    func run() async {
        _ = await reader.read()
        try? await Task.sleep(for: .seconds(1))
        while !Task.isCancelled {
            apps = await reader.read()
            try? await Task.sleep(for: .seconds(5), tolerance: .seconds(1))
        }
    }
}

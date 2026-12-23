import LookoutCore
import Observation

/// What the Disk wear cards show, read off the main thread and only while they are visible.
@MainActor
@Observable
final class DiskWear {
    private(set) var health: SSDHealth?
    private(set) var log: DiskLog?
    private(set) var apps: [AppDiskUse] = []
    /// The first read is done, so a missing value is not one still coming.
    private(set) var isLoaded = false

    /// Reads again every 10 seconds until the task is cancelled.
    func run() async {
        while !Task.isCancelled {
            let found = await Task.detached(priority: .utility) {
                let health = SSDHealthReader.read()
                return (health, DiskLogStore.record(health: health), AppDiskReader.read())
            }.value
            (health, log, apps) = found
            isLoaded = true
            try? await Task.sleep(for: .seconds(10), tolerance: .seconds(2))
        }
    }
}

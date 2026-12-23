import Foundation
import GuBoxCore
import Observation

/// The battery's last 24 hours and its health, for its card on Overview. Kept while the dashboard is open,
/// so going back to Overview does not read macOS's log again.
@MainActor
@Observable
final class BatteryHistory {
    nonisolated static let span: TimeInterval = 24 * 3600

    /// Oldest first; the last one is now.
    private(set) var samples: [BatterySample] = []
    /// Nil on Macs without a battery.
    private(set) var status = BatteryReader.read()
    private(set) var health: BatteryReader.Health?
    /// The log was read, so what is missing is not still coming.
    private(set) var isLoaded = false

    /// Adds the current level every minute until the task is cancelled.
    func run() async {
        guard status != nil else { return }
        // After a while on another page there may be a gap.
        if samples.last.map({ $0.date.timeIntervalSinceNow < -600 }) ?? true {
            async let past = Task.detached(priority: .utility) {
                BatteryHistoryReader.read(since: Date(timeIntervalSinceNow: -Self.span))
            }.value
            health = await Task.detached(priority: .utility) { BatteryReader.readHealth() }.value
            samples = await past
            isLoaded = true
        }
        while !Task.isCancelled {
            addNow()
            try? await Task.sleep(for: .seconds(60), tolerance: .seconds(10))
        }
    }

    private func addNow() {
        status = BatteryReader.read()
        guard let status else { return }
        let now = Date()
        samples.removeAll { $0.date < now - Self.span }
        samples.append(BatterySample(date: now, level: status.level, onPower: status.onPower))
    }
}

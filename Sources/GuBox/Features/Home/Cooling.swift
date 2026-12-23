import GuBoxCore
import Observation

/// Temperatures and fans, for their card on Overview. Read only while it is visible.
@MainActor
@Observable
final class Cooling {
    private(set) var temperatures: [TemperatureSensor: Double] = [:]
    private(set) var fans: [Fan] = []
    private(set) var isLoaded = false
    @ObservationIgnored private let sensors = Sensors()

    /// Reads again every 5 seconds until the task is cancelled.
    func run() async {
        while !Task.isCancelled {
            (temperatures, fans) = await sensors.read()
            isLoaded = true
            try? await Task.sleep(for: .seconds(5), tolerance: .seconds(1))
        }
    }

    /// Keeps the readers, and the milliseconds they take, off the main thread.
    private actor Sensors {
        private let temperature = TemperatureReader()
        private let fan = FanReader()

        func read() -> ([TemperatureSensor: Double], [Fan]) {
            (temperature.read(Set(TemperatureSensor.allCases)), fan.read())
        }
    }
}

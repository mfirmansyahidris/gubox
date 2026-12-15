import Observation

/// Runs `body` now and again whenever any observable property it read changes.
/// Lets AppKit code (status item, window controllers) react to `@Observable` models.
@MainActor
enum ObservationLoop {
    static func run(_ body: @escaping @MainActor @Sendable () -> Void) {
        withObservationTracking {
            body()
        } onChange: {
            Task { @MainActor in run(body) }
        }
    }
}

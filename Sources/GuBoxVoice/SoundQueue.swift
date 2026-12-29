import Foundation
import os

/// Sound on its way to guBOX Mic. It arrives in pieces and leaves a few milliseconds at a time
/// on Core Audio's own thread, so nothing here allocates memory while it is read.
final class SoundQueue: @unchecked Sendable {
    /// Silence put in front, so that a piece that comes a little late leaves no gap.
    static let cushion = 2_400
    private static let capacity = 1 << 17

    private let memory = UnsafeMutablePointer<Float>.allocate(capacity: capacity)
    private let lock = OSAllocatedUnfairLock()
    private var start = 0
    private var stored = 0
    private var isFlowing = false

    init() { memory.initialize(repeating: 0, count: Self.capacity) }
    deinit { memory.deallocate() }

    var count: Int { lock.withLock { stored } }

    /// The microphone and guBOX Mic don't run at exactly the same speed. What piles up is
    /// taken out of silence, or of anything once it is a quarter of a second.
    func write(_ samples: [Float], isSilent: Bool) {
        lock.withLock {
            if !isFlowing {
                start = 0
                stored = 0
                for _ in 0..<Self.cushion { append(0) }
                isFlowing = true
            }
            let extra = stored - Self.cushion
            let skipped = extra > (isSilent ? Self.cushion : 12_000) ? min(extra, samples.count) : 0
            for sample in samples.dropFirst(skipped) { append(sample) }
        }
    }

    private func append(_ sample: Float) {
        guard stored < Self.capacity else { return }
        memory[(start + stored) & (Self.capacity - 1)] = sample
        stored += 1
    }

    func read(into output: UnsafeMutablePointer<Float>, count: Int) {
        lock.lock()
        defer { lock.unlock() }
        let given = min(count, stored)
        for index in 0..<given { output[index] = memory[(start + index) & (Self.capacity - 1)] }
        for index in given..<count { output[index] = 0 }
        start = (start + given) & (Self.capacity - 1)
        stored -= given
        if given < count { isFlowing = false }
    }
}

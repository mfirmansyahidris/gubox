import AVFoundation

/// Plays a test back through the Mac's speakers or headphones. The test is only in memory.
@MainActor
final class TestPlayer: NSObject, AVAudioPlayerDelegate {
    /// How long a test can be, in samples: 15 seconds.
    nonisolated static let limit = 15 * 48_000

    private var player: AVAudioPlayer?
    private var finished: (() -> Void)?

    /// False when it can't be played.
    func play(_ sound: Data, finished: @escaping () -> Void) -> Bool {
        stop()
        guard let player = try? AVAudioPlayer(data: sound) else { return false }
        player.delegate = self
        guard player.play() else { return false }
        self.player = player
        self.finished = finished
        return true
    }

    func stop() {
        player?.stop()
        player = nil
        finished = nil
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        let ended = ObjectIdentifier(player)
        DispatchQueue.main.async {
            MainActor.assumeIsolated { [weak self] in
                guard let self, let current = self.player, ObjectIdentifier(current) == ended else { return }
                let finished = self.finished
                stop()
                finished?()
            }
        }
    }

    /// The samples as a WAV file: mono, 48 kHz, 16 bits.
    nonisolated static func wave(_ samples: [Float]) -> Data {
        var data = Data(capacity: 44 + samples.count * 2)
        func add<T: FixedWidthInteger>(_ value: T) { withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) } }
        let size = UInt32(samples.count * 2)
        data.append(contentsOf: Array("RIFF".utf8))
        add(36 + size)
        data.append(contentsOf: Array("WAVEfmt ".utf8))
        add(UInt32(16))
        add(UInt16(1))
        add(UInt16(1))
        add(UInt32(48_000))
        add(UInt32(96_000))
        add(UInt16(2))
        add(UInt16(16))
        data.append(contentsOf: Array("data".utf8))
        add(size)
        for sample in samples { add(Int16(max(-1, min(1, sample)) * 32_767)) }
        return data
    }
}

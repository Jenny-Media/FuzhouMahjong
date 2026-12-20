import AVFoundation

/// A short, locally generated tap. Respect the silent switch and other audio.
public actor TableCue {
    public enum Sound: Sendable { case card, stone }

    private let sound: Sound
    private var player: AVAudioPlayer?

    public init(_ sound: Sound) {
        self.sound = sound
    }

    public nonisolated func tap() {
        // Creating and starting the player can activate the audio session synchronously.
        Task { [weak self] in await self?.playTap() }
    }

    private func playTap() {
        if player == nil {
            guard (try? AVAudioSession.sharedInstance().setCategory(.ambient)) != nil else { return }
            player = try? AVAudioPlayer(data: Self.sample(sound))
        }
        player?.currentTime = 0
        player?.play()
    }

    private static func sample(_ sound: Sound) -> Data {
        let rate = 22_050
        let count = rate / 16
        var wave = Data()
        func word(_ number: Int, length: Int) {
            for index in 0..<length { wave.append(UInt8(truncatingIfNeeded: number >> (8 * index))) }
        }
        wave.append(contentsOf: "RIFF".utf8)
        word(36 + count * 2, length: 4)
        wave.append(contentsOf: "WAVEfmt ".utf8)
        word(16, length: 4)
        word(1, length: 2)
        word(1, length: 2)
        word(rate, length: 4)
        word(rate * 2, length: 4)
        word(2, length: 2)
        word(16, length: 2)
        wave.append(contentsOf: "data".utf8)
        word(count * 2, length: 4)
        for index in 0..<count {
            let t = Double(index) / Double(rate)
            let phase = 2 * Double.pi * t
            let sample: Double = switch sound {
            case .card: 6_000 * (sin(440 * phase) + 0.33 * sin(930 * phase)) * exp(-104 * t)
            case .stone: 5_000 * (sin(860 * phase) + 0.45 * sin(2_180 * phase)) * exp(-140 * t)
            }
            word(Int(sample), length: 2)
        }
        return wave
    }
}

import AVFoundation

/// A short, locally generated tap. Respect the silent switch and other audio.
actor CardTableCue {
    private var player: AVAudioPlayer?

    nonisolated func tap() {
        // Creating and starting the player can activate the audio session synchronously.
        Task { [weak self] in await self?.playTap() }
    }

    private func playTap() {
        if player == nil {
            guard (try? AVAudioSession.sharedInstance().setCategory(.ambient)) != nil else { return }
            player = try? AVAudioPlayer(data: Self.sample)
        }
        player?.currentTime = 0
        player?.play()
    }

    private static let sample: Data = {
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
            let tone = sin(2 * Double.pi * 440 * t) + 0.33 * sin(2 * Double.pi * 930 * t)
            word(Int(6_000 * tone * exp(-104 * t)), length: 2)
        }
        return wave
    }()
}

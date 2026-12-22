import AVFoundation

/// Small bells for the string lights. Each light you touch rings the next note of "Jingle Bells"
/// (James Lord Pierpont, 1857). The sounds are made here, and the audio engine runs only while
/// something rings.
final class Bells {
    private let engine = AVAudioEngine()
    private var players: [AVAudioPlayerNode] = []
    private var notes: [Int: AVAudioPCMBuffer] = [:]
    private var next = 0, turn = 0
    private var lastRing = Date.distantPast
    private var rest: Timer?
    private let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1)!

    // Semitones above C5.
    private static let tune = [4, 4, 4, 4, 4, 4, 4, 7, 0, 2, 4, 5, 5, 5, 5, 5, 4, 4, 4, 4, 2, 2, 4, 2, 7,
                               4, 4, 4, 4, 4, 4, 4, 7, 0, 2, 4, 5, 5, 5, 5, 5, 4, 4, 4, 7, 7, 5, 2, 0]

    func ring() {
        if players.isEmpty {
            for _ in 0..<6 {
                let player = AVAudioPlayerNode()
                engine.attach(player)
                engine.connect(player, to: engine.mainMixerNode, format: format)
                players.append(player)
            }
            engine.mainMixerNode.outputVolume = 0.32
        }
        if Date().timeIntervalSince(lastRing) > 6 { next = 0 }  // start the tune over after a pause
        lastRing = Date()
        if !engine.isRunning {
            do { try engine.start() } catch { return }
        }
        let player = players[turn % players.count]
        turn += 1
        player.stop()
        player.scheduleBuffer(note(Self.tune[next % Self.tune.count]))
        player.play()
        next += 1

        rest?.invalidate()
        rest = Timer.scheduledTimer(withTimeInterval: 2.5, repeats: false) { [weak self] _ in
            self?.players.forEach { $0.stop() }
            self?.engine.stop()
        }
    }

    private func note(_ semitones: Int) -> AVAudioPCMBuffer {
        if let ready = notes[semitones] { return ready }
        let rate = format.sampleRate, count = Int(rate * 1.5)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count))!
        buffer.frameLength = AVAudioFrameCount(count)
        let pitch = 523.25 * pow(2, Double(semitones) / 12)
        // The overtones of a small bell: the higher ones fade first.
        let tones: [(Double, Double, Double)] = [(1, 0.55, 3.2), (2.0, 0.26, 4.4), (3.01, 0.16, 6.5), (5.4, 0.12, 11), (8.9, 0.05, 20)]
        let out = buffer.floatChannelData![0]
        for i in 0..<count {
            let t = Double(i) / rate
            let start = min(1, t * 700), end = min(1, Double(count - i) / (rate * 0.05))
            out[i] = Float(tones.reduce(0) { $0 + sin(2 * .pi * pitch * $1.0 * t) * $1.1 * exp(-t * $1.2) } * start * end * 0.6)
        }
        notes[semitones] = buffer
        return buffer
    }
}

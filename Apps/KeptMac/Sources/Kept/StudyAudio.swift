import AVFoundation
import KeptCore
import KeptUI
import SwiftUI

/// Pronunciation and answer sounds. The switches belong to the device, not the vault.
@MainActor
final class StudyAudio {
    enum Cue: CaseIterable {
        case correct, wrong, complete

        /// Frequency in hertz and start time in seconds.
        fileprivate var notes: [(pitch: Double, start: Double)] {
            switch self {
            case .correct: [(659.25, 0), (987.77, 0.09)]
            case .wrong: [(233.08, 0), (174.61, 0.13)]
            case .complete: [(523.25, 0), (659.25, 0.12), (783.99, 0.24), (1046.5, 0.36)]
            }
        }
    }

    static let shared = StudyAudio()
    static let speaksAnswers = "speaksAnswers"
    static let playsSounds = "playsSounds"

    private let synthesizer = AVSpeechSynthesizer()
    private let players: [Cue: AVAudioPlayer]

    private init() {
        UserDefaults.standard.register(defaults: [Self.speaksAnswers: true, Self.playsSounds: true])
        #if os(iOS)
        // Mix with music and follow the silent switch.
        try? AVAudioSession.sharedInstance().setCategory(.ambient)
        #endif
        players = Cue.allCases.reduce(into: [:]) { $0[$1] = try? AVAudioPlayer(data: Self.wave($1.notes)) }
    }

    func speak(_ card: Card, after delay: TimeInterval = 0) {
        synthesizer.stopSpeaking(at: .immediate)
        let utterance = AVSpeechUtterance(string: card.spokenTerm)
        utterance.voice = AVSpeechSynthesisVoice(language: "en-US")
        utterance.preUtteranceDelay = delay
        synthesizer.speak(utterance)
    }

    func play(_ cue: Cue) {
        guard UserDefaults.standard.bool(forKey: Self.playsSounds), let player = players[cue] else { return }
        player.currentTime = 0
        player.play()
    }

    /// Say the answer after the cue, so they do not overlap.
    func speakAnswer(_ card: Card) {
        guard UserDefaults.standard.bool(forKey: Self.speaksAnswers) else { return }
        speak(card, after: 0.35)
    }

    /// 16-bit mono WAV with a short fade on each note.
    static func wave(_ notes: [(pitch: Double, start: Double)]) -> Data {
        let rate = 44_100.0, length = 0.45
        let count = Int(((notes.last?.start ?? 0) + length) * rate)
        var data = Data()
        func append<T: FixedWidthInteger>(_ value: T) { withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) } }
        data.append(contentsOf: Array("RIFF".utf8)); append(UInt32(36 + count * 2))
        data.append(contentsOf: Array("WAVEfmt ".utf8)); append(UInt32(16)); append(UInt16(1)); append(UInt16(1))
        append(UInt32(rate)); append(UInt32(rate) * 2); append(UInt16(2)); append(UInt16(16))
        data.append(contentsOf: Array("data".utf8)); append(UInt32(count * 2))
        for index in 0..<count {
            let time = Double(index) / rate
            var level = 0.0
            for note in notes where time >= note.start && time < note.start + length {
                let age = time - note.start
                level += sin(2 * .pi * note.pitch * age) * min(1, age / 0.005) * exp(-age * 9) * min(1, (length - age) / 0.02)
            }
            append(Int16(max(-1, min(1, level * 0.3)) * Double(Int16.max)))
        }
        return data
    }
}

struct SoundSettings: View {
    @AppStorage(StudyAudio.speaksAnswers) private var speaksAnswers = true
    @AppStorage(StudyAudio.playsSounds) private var playsSounds = true

    var body: some View {
        Section("Sound") {
            Toggle("Say the word after each answer", isOn: $speaksAnswers)
            Toggle("Answer and completion sounds", isOn: $playsSounds)
        }
    }
}

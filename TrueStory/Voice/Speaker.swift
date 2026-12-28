import AVFoundation

/// Says words out loud with Apple's built-in German or English voice: the "standard" pronunciation.
@MainActor
final class Speaker {
    static let shared = Speaker()
    private let synthesizer = AVSpeechSynthesizer()

    func say(_ text: String, localeID: String, slow: Bool = true) {
        try? AudioSessionSetup.activate()
        synthesizer.stopSpeaking(at: .immediate)
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: localeID)
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * (slow ? 0.8 : 1)
        synthesizer.speak(utterance)
    }
}

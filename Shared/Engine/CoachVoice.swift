#if os(iOS) || os(watchOS)
import AVFoundation

/// Annonces parlées pendant une séance. La musique baisse le temps de la phrase puis reprend.
@MainActor
public final class CoachVoice: NSObject, AVSpeechSynthesizerDelegate {
    public static let shared = CoachVoice()
    private let synthesizer = AVSpeechSynthesizer()

    private override init() {
        super.init()
        synthesizer.delegate = self
    }

    public func say(_ text: String) {
        let session = AVAudioSession.sharedInstance()
        do {
            #if os(iOS)
            try session.setCategory(.playback, mode: .voicePrompt, options: [.duckOthers, .interruptSpokenAudioAndMixWithOthers])
            #else
            try session.setCategory(.playback, mode: .default, options: [.duckOthers])
            #endif
            try session.setActive(true)
        } catch {
            // Sans session audio (appel en cours), la phrase est abandonnée ; l'écran et les vibrations restent.
            return
        }
        if synthesizer.isSpeaking { synthesizer.stopSpeaking(at: .immediate) }
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: AppLanguage.current.voice)
        synthesizer.speak(utterance)
    }

    public nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in
            guard !self.synthesizer.isSpeaking else { return }
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }
}
#endif

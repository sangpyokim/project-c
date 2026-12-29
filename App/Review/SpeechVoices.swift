import AVFoundation

/// 예문 읽기 음성 고르기.
/// 설정에서 고른 음성이 있으면 그걸 쓰고, 없으면 설치된 영어 음성 중 가장 좋은 것을 쓴다.
/// 재미용 음성(Albert, Bells…)과 옛 Eloquence 음성(Eddy, Grandma…)은 읽기용으로 쓰지 않는다.
@MainActor
enum SpeechVoices {
    /// 설정 › 손쉬운 사용 › 읽기 및 말하기 › 음성에서 새 음성을 받거나 지우면 다시 고른다.
    private static var cachedAuto: AVSpeechSynthesisVoice?
    private static var observer: NSObjectProtocol?

    /// 읽기용 영어 음성, 좋은 것부터 (품질 > 미국 영어 > 이름).
    static func englishVoices() -> [AVSpeechSynthesisVoice] {
        AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.language.hasPrefix("en") && isReadingVoice($0) }
            .sorted { a, b in
                if a.quality != b.quality { return a.quality.rawValue > b.quality.rawValue }
                let aUS = a.language == "en-US", bUS = b.language == "en-US"
                if aUS != bUS { return aUS }
                return a.name < b.name
            }
    }

    /// 지금 읽을 때 쓸 음성.
    static func current() -> AVSpeechSynthesisVoice? {
        if let chosen = chosenVoice() { return chosen }
        observeVoiceChanges()
        if cachedAuto == nil {
            cachedAuto = englishVoices().first ?? AVSpeechSynthesisVoice(language: "en-US")
        }
        return cachedAuto
    }

    /// 설정에서 고른 음성. 고르지 않았거나 그 음성이 지워졌으면 nil.
    static func chosenVoice() -> AVSpeechSynthesisVoice? {
        guard let id = UserDefaults.standard.string(forKey: SettingsKey.speechVoice), !id.isEmpty else { return nil }
        return AVSpeechSynthesisVoice(identifier: id)
    }

    static func qualityLabel(_ voice: AVSpeechSynthesisVoice) -> String {
        switch voice.quality {
        case .premium: "최고 품질"
        case .enhanced: "고품질"
        default: "기본"
        }
    }

    static func regionLabel(_ voice: AVSpeechSynthesisVoice) -> String {
        Locale.current.localizedString(forIdentifier: voice.language) ?? voice.language
    }

    private static func isReadingVoice(_ voice: AVSpeechSynthesisVoice) -> Bool {
        if voice.voiceTraits.contains(.isNoveltyVoice) || voice.voiceTraits.contains(.isPersonalVoice) { return false }
        let id = voice.identifier
        return !id.hasPrefix("com.apple.speech.synthesis.voice.") && !id.hasPrefix("com.apple.eloquence.")
    }

    private static func observeVoiceChanges() {
        guard observer == nil else { return }
        observer = NotificationCenter.default.addObserver(
            forName: AVSpeechSynthesizer.availableVoicesDidChangeNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated { cachedAuto = nil }
        }
    }
}

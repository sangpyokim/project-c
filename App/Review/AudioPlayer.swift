import Foundation
import AVFoundation
import os

/// 카드 소리 재생. 파일 목록을 순서대로 재생하고, 다음 카드로 넘어가면 멈춘다.
/// 다음 카드 소리는 `preload`로 미리 열어 두어서, 카드가 뜨자마자 바로 재생한다.
/// 예문은 파일이 없으므로 기기에 들어 있는 영어 음성으로 읽는다(`speak`, 오프라인).
@MainActor
final class AudioPlayer: NSObject, AVAudioPlayerDelegate, AVSpeechSynthesizerDelegate {
    private var player: AVAudioPlayer?
    /// 예문을 처음 읽을 때 만든다(읽지 않으면 음성 엔진을 띄우지 않는다).
    private var synthesizer: AVSpeechSynthesizer?
    private var utteranceID: ObjectIdentifier?
    private lazy var englishVoice: AVSpeechSynthesisVoice? = Self.bestEnglishVoice()
    /// 오디오 세션 설정·활성화는 수십 ms 걸릴 수 있어 메인 스레드 밖에서, 순서대로 한다.
    private static let sessionQueue = DispatchQueue(label: "com.mark.projectc.flashcards.audio-session", qos: .userInitiated)
    private var queue: [URL] = []
    /// 미리 열어 둔 플레이어 (오래된 것부터 버린다)
    private var prepared: [URL: AVAudioPlayer] = [:]
    private var preparedOrder: [URL] = []
    private let preparedLimit = 8
    private var playInSilentMode = true
    private var playbackRequest: UUID?
    private let logger = Logger(subsystem: "com.mark.projectc.flashcards", category: "sound")

    func configure(playInSilentMode: Bool) {
        self.playInSilentMode = playInSilentMode
    }

    /// 공부 화면을 떠날 때: 소리를 멈추고, 미리 열어 둔 플레이어를 버리고, 세션을 끈다.
    func deactivate() {
        stop()
        prepared.removeAll()
        preparedOrder.removeAll()
    }

    /// 지금 재생 중인 소리를 멈추고 `filenames`를 처음부터 차례로 재생한다.
    func play(_ filenames: [String], in directory: URL) {
        stop()
        queue = filenames.map { url(for: $0, in: directory) }
        guard !queue.isEmpty else { return }
        startPlayback { player in player.playNext() }
    }

    /// 곧 재생할 파일을 미리 연다. 카드가 화면에 뜬 뒤에 부른다.
    func preload(_ filenames: [String], in directory: URL) {
        for name in filenames {
            let url = url(for: name, in: directory)
            guard prepared[url] == nil else { continue }
            guard let next = try? AVAudioPlayer(contentsOf: url) else { continue }
            // prepareToPlay()는 오디오 세션도 켠다. 여기서는 파일만 미리 연다.
            prepared[url] = next
            preparedOrder.append(url)
        }
        while preparedOrder.count > preparedLimit {
            prepared.removeValue(forKey: preparedOrder.removeFirst())
        }
    }

    func stop() {
        queue.removeAll()
        player?.delegate = nil
        player?.stop()
        player = nil
        utteranceID = nil
        synthesizer?.stopSpeaking(at: .immediate)
        guard playbackRequest != nil else { return }
        playbackRequest = nil
        let logger = logger
        Self.sessionQueue.async {
            do {
                try AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            } catch {
                logger.error("오디오 세션 비활성화 실패: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    /// 예문 읽기: 재생 중인 소리를 멈추고 문장을 영어 음성으로 읽는다. 다시 누르면 처음부터 읽는다.
    func speak(_ text: String) {
        stop()
        startPlayback { player in player.speakUtterance(text) }
    }

    private func speakUtterance(_ text: String) {
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = englishVoice
        // 기본 속도(0.5)는 학습용으로 약간 빠르다.
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * 0.92
        let synthesizer = self.synthesizer ?? AVSpeechSynthesizer()
        synthesizer.usesApplicationAudioSession = true
        synthesizer.delegate = self
        self.synthesizer = synthesizer
        utteranceID = ObjectIdentifier(utterance)
        synthesizer.speak(utterance)
    }

    /// 설치된 미국 영어 음성 중 가장 좋은 것(프리미엄 > 향상됨 > 기본).
    /// 설정 › 손쉬운 사용 › 읽기 및 말하기 › 음성에서 더 좋은 음성을 받으면 그걸 쓴다.
    private static func bestEnglishVoice() -> AVSpeechSynthesisVoice? {
        let voices = AVSpeechSynthesisVoice.speechVoices().filter { $0.language == "en-US" }
        return voices.max { $0.quality.rawValue < $1.quality.rawValue } ?? AVSpeechSynthesisVoice(language: "en-US")
    }

    private func url(for name: String, in directory: URL) -> URL {
        directory.appendingPathComponent((name as NSString).lastPathComponent)
    }

    private func startPlayback(_ play: @escaping @MainActor (AudioPlayer) -> Void) {
        let request = UUID()
        playbackRequest = request
        let playsInSilentMode = playInSilentMode
        let logger = logger
        Task {
            guard playbackRequest == request else { return }
            let active: Bool = await withCheckedContinuation { continuation in
                Self.sessionQueue.async {
                    let session = AVAudioSession.sharedInstance()
                    do {
                        try session.setCategory(
                            playsInSilentMode ? .playback : .ambient,
                            options: playsInSilentMode ? [.duckOthers] : []
                        )
                        try session.setActive(true)
                        continuation.resume(returning: true)
                    } catch {
                        logger.error("오디오 세션 활성화 실패: \(error.localizedDescription, privacy: .public)")
                        continuation.resume(returning: false)
                    }
                }
            }
            guard playbackRequest == request else { return }
            if active {
                play(self)
            } else {
                stop()
            }
        }
    }

    /// 미리 열어 둔 플레이어가 있으면 그걸 쓴다. 한 번 쓴 플레이어는 목록에서 뺀다.
    private func takePlayer(for url: URL) throws -> AVAudioPlayer {
        if let ready = prepared.removeValue(forKey: url) {
            preparedOrder.removeAll { $0 == url }
            ready.currentTime = 0
            return ready
        }
        return try AVAudioPlayer(contentsOf: url)
    }

    private func playNext() {
        while !queue.isEmpty {
            let url = queue.removeFirst()
            do {
                let next = try takePlayer(for: url)
                next.delegate = self
                player = next
                if next.play() {
                    #if DEBUG
                    print("SOUND_PLAY \(url.lastPathComponent)")
                    #endif
                    return
                }
            } catch {
                logger.error("소리 파일을 열 수 없습니다: \(url.lastPathComponent, privacy: .public) \(error.localizedDescription, privacy: .public)")
                #if DEBUG
                print("SOUND_ERROR \(url.lastPathComponent) \(error.localizedDescription)")
                #endif
            }
        }
        stop()
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        let id = ObjectIdentifier(player)
        Task { @MainActor in
            guard self.player.map(ObjectIdentifier.init) == id else { return }
            self.playNext()
        }
    }

    nonisolated func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        audioPlayerDidFinishPlaying(player, successfully: false)
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor in
            guard self.utteranceID == id else { return }
            self.stop()
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        speechSynthesizer(synthesizer, didFinish: utterance)
    }
}

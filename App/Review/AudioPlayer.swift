import Foundation
import AVFoundation
import os

/// 카드 소리 재생. 파일 목록을 순서대로 재생하고, 다음 카드로 넘어가면 멈춘다.
/// 다음 카드 소리는 `preload`로 미리 열어 두어서, 카드가 뜨자마자 바로 재생한다.
@MainActor
final class AudioPlayer: NSObject, AVAudioPlayerDelegate {
    private var player: AVAudioPlayer?
    private var queue: [URL] = []
    /// 미리 열어 둔 플레이어 (오래된 것부터 버린다)
    private var prepared: [URL: AVAudioPlayer] = [:]
    private var preparedOrder: [URL] = []
    private let preparedLimit = 8
    private var sessionActive = false
    private let logger = Logger(subsystem: "com.mark.projectc.flashcards", category: "sound")

    /// "무음 모드에서도 재생" 설정에 따라 카테고리를 고른다.
    func configureSession(playInSilentMode: Bool) {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(playInSilentMode ? .playback : .ambient, mode: .default, options: [.duckOthers])
        } catch {
            logger.error("오디오 세션 설정 실패: \(error.localizedDescription, privacy: .public)")
        }
        activateSession()
    }

    /// 지금 재생 중인 소리를 멈추고 `filenames`를 처음부터 차례로 재생한다.
    func play(_ filenames: [String], in directory: URL) {
        stop()
        queue = filenames.map { url(for: $0, in: directory) }
        guard !queue.isEmpty else { return }
        if !sessionActive { activateSession() }
        playNext()
    }

    /// 곧 재생할 파일을 미리 연다. 카드가 화면에 뜬 뒤에 부른다.
    func preload(_ filenames: [String], in directory: URL) {
        for name in filenames {
            let url = url(for: name, in: directory)
            guard prepared[url] == nil else { continue }
            guard let next = try? AVAudioPlayer(contentsOf: url) else { continue }
            next.prepareToPlay()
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
    }

    private func url(for name: String, in directory: URL) -> URL {
        directory.appendingPathComponent((name as NSString).lastPathComponent)
    }

    private func activateSession() {
        do {
            try AVAudioSession.sharedInstance().setActive(true)
            sessionActive = true
        } catch {
            sessionActive = false
            logger.error("오디오 세션 활성화 실패: \(error.localizedDescription, privacy: .public)")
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
                var started = next.play()
                if !started {
                    // 전화 등으로 오디오 세션이 꺼졌으면 다시 켜고 한 번 더 시도한다.
                    activateSession()
                    started = next.play()
                }
                if started {
                    logger.notice("SOUND_PLAY \(url.lastPathComponent, privacy: .public)")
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
        player = nil
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in
            guard self.player === player else { return }
            self.playNext()
        }
    }
}

import Foundation
import AVFoundation
import os

/// 카드 소리 재생. 파일 목록을 순서대로 재생하고, 다음 카드로 넘어가면 멈춘다.
@MainActor
final class AudioPlayer: NSObject, AVAudioPlayerDelegate {
    private var player: AVAudioPlayer?
    private var queue: [URL] = []
    private let logger = Logger(subsystem: "com.mark.projectc.flashcards", category: "sound")

    /// "무음 모드에서도 재생" 설정에 따라 카테고리를 고른다.
    func configureSession(playInSilentMode: Bool) {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(playInSilentMode ? .playback : .ambient, mode: .default, options: [.duckOthers])
        } catch {
            logger.error("오디오 세션 설정 실패: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// 지금 재생 중인 소리를 멈추고 `filenames`를 처음부터 차례로 재생한다.
    func play(_ filenames: [String], in directory: URL) {
        stop()
        queue = filenames.map { directory.appendingPathComponent(($0 as NSString).lastPathComponent) }
        guard !queue.isEmpty else { return }
        try? AVAudioSession.sharedInstance().setActive(true)
        playNext()
    }

    func stop() {
        queue.removeAll()
        player?.delegate = nil
        player?.stop()
        player = nil
    }

    private func playNext() {
        while !queue.isEmpty {
            let url = queue.removeFirst()
            do {
                let next = try AVAudioPlayer(contentsOf: url)
                next.delegate = self
                player = next
                if next.play() {
                    logger.notice("SOUND_PLAY \(url.lastPathComponent, privacy: .public)")
                    print("SOUND_PLAY \(url.lastPathComponent)")
                    return
                }
            } catch {
                logger.error("소리 파일을 열 수 없습니다: \(url.lastPathComponent, privacy: .public) \(error.localizedDescription, privacy: .public)")
                print("SOUND_ERROR \(url.lastPathComponent) \(error.localizedDescription)")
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

import Foundation
import AnkiKit
import os

/// 앱에 넣어 둔 예문·동의어(`NoteExtras.json`)를 노트 ID로 찾는다.
///
/// 파일은 약 1MB라서 처음 읽을 때 수십 ms가 걸린다. 공부 화면을 열면 `warmUp()`으로 백그라운드에서
/// 미리 읽어 두고, 공부 화면에서는 이미 읽힌 사전을 쓴다. (`static let`은 처음 한 번만,
/// 스레드 안전하게 초기화된다. 백그라운드에서 읽는 중에 메인에서 부르면 끝날 때까지 기다린다.)
enum NoteExtraStore {
    static let all: [Int64: NoteExtra] = load()

    static func extra(for noteId: Int64) -> NoteExtra? {
        all[noteId]
    }

    static func warmUp() {
        Task.detached(priority: .utility) { _ = all.count }
    }

    private static func load() -> [Int64: NoteExtra] {
        let logger = Logger(subsystem: "com.mark.projectc.flashcards", category: "extras")
        guard let url = Bundle.main.url(forResource: "NoteExtras", withExtension: "json") else {
            logger.error("NoteExtras.json이 앱에 없습니다")
            return [:]
        }
        do {
            let start = Perf.now()
            let result = try NoteExtra.decodeAll(from: Data(contentsOf: url))
            Perf.log("extras.load \(result.count)개 \(Perf.ms(since: start))ms")
            return result
        } catch {
            logger.error("NoteExtras.json을 읽지 못했습니다: \(error.localizedDescription, privacy: .public)")
            return [:]
        }
    }
}

/// 원본 ETS 노트의 오타를 표시할 때만 고쳐서, 기존 노트와 복습 기록을 그대로 참조한다.
enum ETSHeadwordCorrection {
    static func apply(to fields: inout [String], noteId: Int64) -> (word: String, originalSound: String)? {
        let original: String
        let corrected: String
        switch noteId {
        case 1767185728191: (original, corrected) = ("gift certification", "gift certificate")
        case 1767185730038: (original, corrected) = ("appropriated", "appropriate")
        default: return nil
        }

        // 같은 ID라도 이미 수정된 노트의 표제어나 음성은 건드리지 않는다.
        guard let first = fields.first, first.hasPrefix(original + " [sound:"),
              let sound = SoundTags.filenames(in: first).first else { return nil }
        fields[0] = corrected + first.dropFirst(original.count)
        return (corrected, sound)
    }
}

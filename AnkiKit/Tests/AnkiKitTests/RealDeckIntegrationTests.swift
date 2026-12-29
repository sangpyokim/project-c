import XCTest
import FSRS
@testable import AnkiKit

/// 프로젝트 루트에 `ETS(DAY).apkg`가 있으면 실제로 파싱한다. 없으면 건너뛴다.
final class RealDeckIntegrationTests: XCTestCase {
    static let apkgURL: URL = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent() // AnkiKitTests
        .deletingLastPathComponent() // Tests
        .deletingLastPathComponent() // AnkiKit
        .deletingLastPathComponent() // 프로젝트 루트
        .appendingPathComponent("ETS(DAY).apkg")

    func test_실제_ETS_덱의_카드_학습상태와_발음을_검증한다() throws {
        try XCTSkipUnless(FileManager.default.fileExists(atPath: Self.apkgURL.path), "ETS(DAY).apkg 없음")

        let work = try TestApkg.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: work) }

        let start = Date()
        let package = try ApkgReader.open(apkg: Self.apkgURL, workingDirectory: work)
        let parseTime = Date().timeIntervalSince(start)
        let collection = package.collection

        XCTAssertEqual(collection.fileKind, .anki21b)
        XCTAssertEqual(package.metaVersion, 3)
        XCTAssertEqual(collection.schemaVersion, 18)
        let has750Voca = collection.visibleDecks.contains { $0.name == "ETS(DAY)::04.750 VOCA" }
        let addedCount = has750Voca ? 200 : 0
        XCTAssertEqual(collection.notes.count, 3155 + addedCount)
        XCTAssertEqual(collection.cards.count, 3155 + addedCount)
        XCTAssertEqual(collection.revlog.count, 0)
        XCTAssertEqual(collection.visibleDecks.count, has750Voca ? 93 : 92, "빈 Default 제외")
        XCTAssertFalse(collection.visibleDecks.contains { $0.name == "Default" })
        XCTAssertEqual(Set(collection.cards.map(collection.homeDeckId(of:))).count, has750Voca ? 89 : 88)
        XCTAssertEqual(package.media.count, 3064 + addedCount)
        XCTAssertTrue(collection.visibleDecks.contains { $0.name == "ETS(DAY)::01.핵심" })
        XCTAssertTrue(collection.visibleDecks.allSatisfy { !$0.name.contains("\u{1f}") })

        // 노트타입 "ETS 단어"
        let notetype = try XCTUnwrap(collection.notetypes.first { $0.name == "ETS 단어" })
        XCTAssertEqual(notetype.fields, ["예문", "뜻"])
        XCTAssertEqual(notetype.templates.map(\.name), ["카드 1"])
        XCTAssertTrue(notetype.css.contains(".replay-button svg"))

        // 첫 카드 (새 카드 순서대로)
        let firstCard = try XCTUnwrap(collection.cards.min { ($0.due, $0.id) < ($1.due, $1.id) })
        let note = try XCTUnwrap(collection.notes.first { $0.id == firstCard.noteId })
        let deckName = try XCTUnwrap(collection.decks.first { $0.id == collection.homeDeckId(of: firstCard) }?.name)
        let rendered = CardRenderer.render(CardRenderRequest(
            notetype: notetype, fieldValues: note.fields, tags: note.tags, deckName: deckName, cardOrd: firstCard.ord
        ))
        XCTAssertTrue(rendered.question.contains("hold"))
        XCTAssertTrue(rendered.question.contains("replay-button"))
        XCTAssertEqual(rendered.questionSounds.count, 1)
        XCTAssertTrue(rendered.answer.contains("들다"))
        XCTAssertEqual(rendered.answerAutoplaySounds, [], "뒷면에서 단어 발음을 다시 자동 재생하지 않는다")
        XCTAssertFalse(rendered.answer.contains("id=answer"))

        // 모든 카드 변환: 전부 새 카드
        let fsrs = SchedulerFactory.makeFSRS()
        let schedules = collection.cards.map {
            AnkiScheduleConverter.convert(card: $0, revlog: [], creationTime: collection.creationTime, importDate: Date(), fsrs: fsrs).schedule
        }
        XCTAssertTrue(schedules.allSatisfy { $0.state == .new && !$0.isSuspended })

        // 모든 노트의 소리 파일이 미디어 목록에 있다.
        let mediaNames = Set(package.media.map(\.name))
        let referenced = Set(collection.notes.flatMap { SoundTags.filenames(in: $0.fields.joined(separator: " ")) })
        XCTAssertEqual(referenced.subtracting(mediaNames), [])

        // 미디어 풀기
        let mediaDir = work.appendingPathComponent("Media")
        let extractStart = Date()
        let saved = try package.extractMedia(to: mediaDir)
        let extractTime = Date().timeIntervalSince(extractStart)
        XCTAssertEqual(saved, 3064 + addedCount)
        let sample = try Data(contentsOf: mediaDir.appendingPathComponent(rendered.questionSounds[0]))
        XCTAssertTrue(sample.starts(with: [0xFF]) || sample.starts(with: Array("ID3".utf8)), "MP3여야 한다")

        print(String(format: "ETS(DAY).apkg: 파싱 %.2fs, 미디어 풀기 %.2fs", parseTime, extractTime))
    }

    func test_750_VOCA_원문의_모든_행과_병합된_카드의_뜻을_검증한다() throws {
        try XCTSkipUnless(FileManager.default.fileExists(atPath: Self.apkgURL.path), "ETS(DAY).apkg 없음")
        let work = try TestApkg.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: work) }
        let package = try ApkgReader.open(apkg: Self.apkgURL, workingDirectory: work)
        let collection = package.collection
        let deck = try XCTUnwrap(collection.visibleDecks.first { $0.name == "ETS(DAY)::04.750 VOCA" },
                                 "750 VOCA 병합 덱이 누락됨")
        let planURL = Self.apkgURL.deletingLastPathComponent()
            .appendingPathComponent("Tools/voca750/plan.json")
        let plan = try JSONDecoder().decode(VocaMergePlan.self, from: Data(contentsOf: planURL))
        let notes = Dictionary(uniqueKeysWithValues: collection.notes.map { ($0.id, $0) })
        let cards = Dictionary(uniqueKeysWithValues: collection.cards.map { ($0.id, $0) })
        let mediaNames = Set(package.media.map(\.name))
        let newCards = plan.cards.filter { $0.originalMeaning == nil }
        let newIDs = Set(newCards.map(\.id))
        XCTAssertEqual(plan.sourceRows.count, 840)
        XCTAssertEqual(Set(plan.sourceRows.map(\.noteId)), Set(plan.cards.map(\.id)))
        XCTAssertEqual(newIDs.count, 200)
        XCTAssertEqual(plan.cards.filter { $0.originalMeaning != nil && $0.originalMeaning != $0.meaning }.count, 65)
        XCTAssertEqual(Set(collection.cards.filter { $0.deckId == deck.id }.map(\.id)), newIDs)

        for expected in plan.cards {
            let note = try XCTUnwrap(notes[expected.id], "노트 누락: \(expected.word)")
            XCTAssertEqual(note.fields.count, 2, expected.word)
            XCTAssertEqual(note.fields.last, expected.meaning, expected.word)
            let card = try XCTUnwrap(cards[expected.id], expected.word)
            XCTAssertEqual(card.noteId, note.id, expected.word)
            if newIDs.contains(expected.id) {
                XCTAssertEqual(note.fields.first, "\(expected.word) [sound:voca750-\(expected.id).mp3]")
                XCTAssertTrue(mediaNames.contains("voca750-\(expected.id).mp3"), expected.word)
                XCTAssertEqual(card.deckId, deck.id, expected.word)
            }
        }

        func key(_ word: String) -> String {
            word.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US"))
                .components(separatedBy: CharacterSet(charactersIn: "-‐‑‒–—").union(.whitespacesAndNewlines))
                .filter { !$0.isEmpty }.joined(separator: " ")
        }
        let newWords = newCards.map { key($0.word) }
        XCTAssertEqual(Set(newWords).count, newWords.count)
        let previousWords = Set(collection.notes.filter { !newIDs.contains($0.id) }.compactMap { note in
            note.fields.first.map { field in
                key(field.components(separatedBy: " [sound:").first ?? field)
            }
        })
        XCTAssertTrue(previousWords.isDisjoint(with: newWords), "기존 표제어와 중복된 신규 카드")
    }
}

private struct VocaMergePlan: Decodable {
    struct SourceRow: Decodable { let noteId: Int64 }
    struct Card: Decodable {
        let id: Int64
        let word: String
        let originalMeaning: String?
        let meaning: String
    }
    let sourceRows: [SourceRow]
    let cards: [Card]
}

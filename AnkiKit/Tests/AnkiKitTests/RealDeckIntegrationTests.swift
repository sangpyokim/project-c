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

    func testParseETSDeck() throws {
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
        XCTAssertEqual(collection.notes.count, 3155)
        XCTAssertEqual(collection.cards.count, 3155)
        XCTAssertEqual(collection.revlog.count, 0)
        XCTAssertEqual(collection.visibleDecks.count, 92, "빈 Default 제외")
        XCTAssertFalse(collection.visibleDecks.contains { $0.name == "Default" })
        XCTAssertEqual(Set(collection.cards.map(collection.homeDeckId(of:))).count, 88)
        XCTAssertEqual(package.media.count, 3064)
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
        XCTAssertEqual(saved, 3064)
        let sample = try Data(contentsOf: mediaDir.appendingPathComponent(rendered.questionSounds[0]))
        XCTAssertTrue(sample.starts(with: [0xFF]) || sample.starts(with: Array("ID3".utf8)), "MP3여야 한다")

        print(String(format: "ETS(DAY).apkg: 파싱 %.2fs, 미디어 풀기 %.2fs", parseTime, extractTime))
    }
}

import XCTest
import FSRS
@testable import AnkiKit

final class ScheduleImportTests: XCTestCase {
    let importDate = Date(timeIntervalSince1970: 1_800_000_000)
    let fsrs = SchedulerFactory.makeFSRS(enableFuzz: false)

    func card(_ id: Int64) -> AnkiCard { Fixture.cards.first { $0.id == id }! }
    func revlog(for id: Int64) -> [AnkiRevlog] { Fixture.revlog.filter { $0.cardId == id } }

    func convert(_ id: Int64) -> (schedule: ImportedCardSchedule, reviews: [ImportedReview]) {
        AnkiScheduleConverter.convert(card: card(id), revlog: revlog(for: id), creationTime: Fixture.crt, importDate: importDate, fsrs: fsrs)
    }

    // MARK: due 변환

    func testNewCardUsesPosition() {
        let result = convert(1001).schedule
        XCTAssertEqual(result.state, .new)
        XCTAssertEqual(result.newPosition, 5)
        XCTAssertEqual(result.deckId, Fixture.childADeckId)
        XCTAssertFalse(result.isSuspended)
        XCTAssertEqual(result.stability, 0)
        XCTAssertNil(result.lastReview)
    }

    func testIntradayLearningDueIsUnixSeconds() {
        let result = convert(1002).schedule
        XCTAssertEqual(result.state, .learning)
        XCTAssertEqual(result.due, Date(timeIntervalSince1970: TimeInterval(Fixture.learningDueTimestamp)))
    }

    func testReviewDueIsDayNumberFromCrt() {
        let result = convert(1004).schedule
        XCTAssertEqual(result.state, .review)
        XCTAssertEqual(result.due, Date(timeIntervalSince1970: TimeInterval(Fixture.crt + 101 * 86_400)))
        XCTAssertEqual(result.scheduledDays, 20)
    }

    func testFilteredDeckUsesOriginalDeckAndDue() {
        let result = convert(1006).schedule
        XCTAssertEqual(result.deckId, Fixture.childADeckId)
        XCTAssertEqual(result.due, Date(timeIntervalSince1970: TimeInterval(Fixture.crt + 150 * 86_400)))
    }

    func testSuspendedAndBuried() {
        XCTAssertTrue(convert(1007).schedule.isSuspended)
        let buried = convert(1010).schedule
        XCTAssertFalse(buried.isSuspended)
        XCTAssertEqual(buried.state, .new)
        XCTAssertEqual(buried.newPosition, 8)
    }

    func testTypeMapping() {
        XCTAssertEqual(AnkiScheduleConverter.state(forAnkiType: 0), .new)
        XCTAssertEqual(AnkiScheduleConverter.state(forAnkiType: 1), .learning)
        XCTAssertEqual(AnkiScheduleConverter.state(forAnkiType: 2), .review)
        XCTAssertEqual(AnkiScheduleConverter.state(forAnkiType: 3), .relearning)
    }

    func testInterpretDueBoundary() {
        let crt: Int64 = 1_600_000_000
        let day = AnkiScheduleConverter.interpretDue(type: 2, due: 1_000_000_000, creationTime: crt, importDate: importDate)
        XCTAssertEqual(day.date, Date(timeIntervalSince1970: TimeInterval(crt + 1_000_000_000 * 86_400)))
        let timestamp = AnkiScheduleConverter.interpretDue(type: 3, due: 1_000_000_001, creationTime: crt, importDate: importDate)
        XCTAssertEqual(timestamp.date, Date(timeIntervalSince1970: 1_000_000_001))
    }

    // MARK: revlog 재생

    func testReplayResetsOnForgetEntry() throws {
        let full = AnkiScheduleConverter.replay(revlog: revlog(for: 1003), cardId: 1003, fsrs: fsrs)
        // 초기화 이후 기록만 재생한 것과 같아야 한다.
        let afterReset = Fixture.revlog.filter { $0.cardId == 1003 && $0.id > 1_651_000_000_000 }
        let partial = AnkiScheduleConverter.replay(revlog: afterReset, cardId: 1003, fsrs: fsrs)
        XCTAssertTrue(full.hasGradedReviews)
        XCTAssertEqual(full.card.stability, partial.card.stability, accuracy: 1e-9)
        XCTAssertEqual(full.card.difficulty, partial.card.difficulty, accuracy: 1e-9)
        XCTAssertEqual(full.card.reps, 3)
        XCTAssertEqual(full.card.lapses, 0)
        XCTAssertEqual(full.card.lastReview, Date(timeIntervalSince1970: 1_652_100_000))

        // 직접 FSRS로 계산한 값과 같아야 한다.
        var expected = Card(due: Date(timeIntervalSince1970: 1_652_000_000))
        expected = try fsrs.next(card: expected, now: Date(timeIntervalSince1970: 1_652_000_000), grade: .good).card
        expected = try fsrs.next(card: expected, now: Date(timeIntervalSince1970: 1_652_000_600), grade: .good).card
        expected = try fsrs.next(card: expected, now: Date(timeIntervalSince1970: 1_652_100_000), grade: .easy).card
        XCTAssertEqual(full.card.stability, expected.stability, accuracy: 1e-9)
        XCTAssertEqual(full.card.difficulty, expected.difficulty, accuracy: 1e-9)

        // 모든 revlog가 ReviewRecord 후보로 나오고, 첫 기록의 stateBefore는 new
        XCTAssertEqual(full.reviews.map(\.revlogId), revlog(for: 1003).map(\.id))
        XCTAssertEqual(full.reviews.first?.stateBefore, .new)
        XCTAssertEqual(full.reviews[3].stateBefore, .new, "초기화 직후 기록은 new 상태에서 시작")
    }

    func testConvertedReviewCardKeepsAnkiStateAndDue() {
        let (schedule, reviews) = convert(1003)
        // state와 due는 Anki cards 행 그대로
        XCTAssertEqual(schedule.state, .review)
        XCTAssertEqual(schedule.due, Date(timeIntervalSince1970: TimeInterval(Fixture.crt + 100 * 86_400)))
        // 기억 상태는 재구성 결과
        let replayed = AnkiScheduleConverter.replay(revlog: revlog(for: 1003), cardId: 1003, fsrs: fsrs)
        XCTAssertEqual(schedule.stability, replayed.card.stability)
        XCTAssertEqual(schedule.difficulty, replayed.card.difficulty)
        XCTAssertEqual(schedule.reps, 3)
        XCTAssertEqual(schedule.lapses, 0)
        XCTAssertEqual(schedule.lastReview, Date(timeIntervalSince1970: 1_652_100_000))
        XCTAssertEqual(reviews.count, 7)
    }

    func testCardDataFallback() {
        let schedule = convert(1004).schedule
        XCTAssertEqual(schedule.stability, 12.5)
        XCTAssertEqual(schedule.difficulty, 6.25)
        XCTAssertEqual(schedule.reps, 4)
        // 마지막 복습일 ≈ due - ivl
        XCTAssertEqual(schedule.lastReview, Date(timeIntervalSince1970: TimeInterval(Fixture.crt + (101 - 20) * 86_400)))
    }

    func testIntervalApproximationFallback() {
        let schedule = convert(1005).schedule
        XCTAssertEqual(schedule.stability, 7)
        XCTAssertEqual(schedule.difficulty, 5)
        XCTAssertEqual(schedule.reps, 3)
        XCTAssertEqual(schedule.lapses, 2)
    }

    func testDesiredRetentionOnlyDataIsIgnored() {
        XCTAssertNil(AnkiScheduleConverter.memoryState(fromCardData: #"{"dr":0.9}"#))
        XCTAssertNil(AnkiScheduleConverter.memoryState(fromCardData: "{}"))
        XCTAssertNil(AnkiScheduleConverter.memoryState(fromCardData: ""))
        XCTAssertEqual(AnkiScheduleConverter.memoryState(fromCardData: #"{"s":3,"d":4.5}"#)?.stability, 3)
    }

    func testImportedReviewCardCanBeScheduledByFSRS() throws {
        // 가져온 상태로 바로 FSRS가 동작해야 한다 (difficulty/stability 범위 오류 없음).
        for id in [Int64(1003), 1004, 1005, 1006] {
            let schedule = convert(id).schedule
            let preview = try fsrs.repeat(card: schedule.fsrsCard, now: importDate)
            XCTAssertNotNil(preview[.good], "card \(id)")
            XCTAssertGreaterThan(preview[.good]!.card.due, importDate)
        }
    }
}

final class ImportMergeTests: XCTestCase {
    func testPlanSplitsInsertAndUpdate() {
        let existing = ExistingImportIDs(notetypes: [1], decks: [10], notes: [100], cards: [1000], reviews: [5])
        let plan = ImportMerge.plan(
            notetypeIds: [1, 2], deckIds: [10, 11], noteIds: [100, 101], cardIds: [1000, 1001], revlogIds: [5, 6, 6],
            existing: existing
        )
        XCTAssertEqual(plan.notetypesToUpdate, [1])
        XCTAssertEqual(plan.notetypesToInsert, [2])
        XCTAssertEqual(plan.decksToUpdate, [10])
        XCTAssertEqual(plan.decksToInsert, [11])
        XCTAssertEqual(plan.notesToUpdate, [100])
        XCTAssertEqual(plan.notesToInsert, [101])
        XCTAssertEqual(plan.cardsToKeep, [1000])
        XCTAssertEqual(plan.cardsToInsert, [1001])
        XCTAssertEqual(plan.reviewsToInsert, [6], "이미 있거나 중복된 revlog id는 건너뛴다")
    }

    func testPlanForCollectionUsesVisibleDecks() throws {
        let collection = AnkiCollection(
            fileKind: .anki21b, schemaVersion: 18, creationTime: 0,
            notetypes: [Fixture.wordNotetype],
            decks: [AnkiDeck(id: 1, name: "Default"), AnkiDeck(id: 10, name: "부모"), AnkiDeck(id: 11, name: "부모::자식")],
            notes: [], cards: [AnkiCard(id: 1, noteId: 1, deckId: 11)], revlog: []
        )
        let plan = ImportMerge.plan(for: collection, existing: ExistingImportIDs())
        XCTAssertEqual(Set(plan.decksToInsert), [10, 11])
    }

    func testDeckMergeKeepsUserLimits() {
        let existing = StoredDeckSettings(id: 10, name: "옛 이름", newCardsPerDay: 5, reviewsPerDay: 50)
        let merged = ImportMerge.mergeDeck(existing: existing, incoming: AnkiDeck(id: 10, name: "새 이름"))
        XCTAssertEqual(merged, StoredDeckSettings(id: 10, name: "새 이름", newCardsPerDay: 5, reviewsPerDay: 50))
        let fresh = ImportMerge.mergeDeck(existing: nil, incoming: AnkiDeck(id: 11, name: "새 덱"))
        XCTAssertNil(fresh.newCardsPerDay)
        XCTAssertNil(fresh.reviewsPerDay)
    }

    func testCardMergeKeepsLearningState() {
        let studied = ImportedCardSchedule(
            deckId: 10, state: .review, due: Date(timeIntervalSince1970: 2_000_000_000), newPosition: 0, isSuspended: false,
            scheduledDays: 30, stability: 40, difficulty: 4, reps: 6, lapses: 1, lastReview: Date(timeIntervalSince1970: 1_990_000_000)
        )
        var incoming = studied
        incoming.deckId = 11
        incoming.state = .new
        incoming.stability = 0
        incoming.reps = 0
        let merged = ImportMerge.mergeCard(existing: StoredCardState(id: 1, schedule: studied), incoming: StoredCardState(id: 1, schedule: incoming))
        XCTAssertEqual(merged.schedule.state, .review)
        XCTAssertEqual(merged.schedule.stability, 40)
        XCTAssertEqual(merged.schedule.reps, 6)
        XCTAssertEqual(merged.schedule.deckId, 11, "덱 이동은 반영")

        let inserted = ImportMerge.mergeCard(existing: nil, incoming: StoredCardState(id: 2, schedule: incoming))
        XCTAssertEqual(inserted.schedule, incoming)
    }
}

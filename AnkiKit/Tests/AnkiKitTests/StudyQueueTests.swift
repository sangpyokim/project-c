import XCTest
import FSRS
@testable import AnkiKit

final class StudyDayTests: XCTestCase {
    var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Seoul")!
        return calendar
    }()

    func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int, _ min: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
    }

    func testFourAMBoundary() {
        let day = StudyDay(rolloverHour: 4, calendar: calendar)
        XCTAssertEqual(day.start(of: date(2026, 12, 2, 3, 59)), date(2026, 12, 1, 4))
        XCTAssertEqual(day.start(of: date(2026, 12, 2, 4, 0)), date(2026, 12, 2, 4))
        XCTAssertEqual(day.start(of: date(2026, 12, 2, 23, 30)), date(2026, 12, 2, 4))
        XCTAssertEqual(day.end(of: date(2026, 12, 2, 3, 59)), date(2026, 12, 2, 4))
        XCTAssertEqual(day.end(of: date(2026, 12, 2, 4, 0)), date(2026, 12, 3, 4))
        XCTAssertEqual(day.start(ofDay: 2, from: date(2026, 12, 31, 10)), date(2027, 1, 2, 4))
        XCTAssertEqual(day.start(ofDay: 0, from: date(2027, 1, 1, 1)), date(2026, 12, 31, 4))
    }
}

final class StudyQueueTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    var dayEnd: Date { now.addingTimeInterval(6 * 3600) }

    // ETS(DAY) 구조를 흉내 낸 덱: 루트 → 01.핵심 → DAY01, DAY02 / 02.기본 → DAY01
    let root: Int64 = 1
    let core: Int64 = 2
    let basic: Int64 = 3
    let coreDay1: Int64 = 21
    let coreDay2: Int64 = 22
    let basicDay1: Int64 = 31

    func hierarchy(rootNew: Int = 20, dayNew: Int = 20, rootReview: Int = 200, dayReview: Int = 200, overrides: [Int64: (Int, Int)] = [:]) -> DeckHierarchy {
        func deck(_ id: Int64, _ name: String, _ new: Int, _ review: Int) -> QueueDeck {
            let limits = overrides[id] ?? (new, review)
            return QueueDeck(id: id, name: name, newCardsPerDay: limits.0, reviewsPerDay: limits.1)
        }
        return DeckHierarchy(decks: [
            deck(root, "ETS(DAY)", rootNew, rootReview),
            deck(core, "ETS(DAY)::01.핵심", dayNew, dayReview),
            deck(basic, "ETS(DAY)::02.기본", dayNew, dayReview),
            deck(coreDay1, "ETS(DAY)::01.핵심::DAY01", dayNew, dayReview),
            deck(coreDay2, "ETS(DAY)::01.핵심::DAY02", dayNew, dayReview),
            deck(basicDay1, "ETS(DAY)::02.기본::DAY01", dayNew, dayReview),
        ])
    }

    func newCards(_ deck: Int64, count: Int, startId: Int64, startPosition: Int) -> [QueueCard] {
        (0..<count).map { i in
            QueueCard(id: startId + Int64(i), deckId: deck, state: .new, due: now, newPosition: startPosition + i)
        }
    }

    func testHierarchy() {
        let h = hierarchy()
        XCTAssertEqual(h.rootIds, [root])
        XCTAssertEqual(h.children(of: root), [core, basic])
        XCTAssertEqual(h.path(from: coreDay1, upTo: root), [coreDay1, core, root])
        XCTAssertEqual(h.path(from: coreDay1, upTo: core), [coreDay1, core])
        XCTAssertNil(h.path(from: basicDay1, upTo: core))
        XCTAssertEqual(h.subtree(of: core), [core, coreDay1, coreDay2])
    }

    /// `ETS(DAY)` 새 카드 20, 각 DAY 덱 새 카드 20 → 루트를 공부하면 전체 20장
    func testParentLimitCapsWholeSession() {
        let cards = newCards(coreDay1, count: 30, startId: 100, startPosition: 0)
            + newCards(coreDay2, count: 30, startId: 200, startPosition: 100)
            + newCards(basicDay1, count: 30, startId: 300, startPosition: 200)
        let queue = StudyQueueBuilder.build(root: root, hierarchy: hierarchy(), cards: cards, doneToday: [], now: now, dayEnd: dayEnd)
        XCTAssertEqual(queue.counts.newCount, 20)
        XCTAssertEqual(queue.newCards, Array(100..<120), "새 카드 순서(due 번호)대로")
    }

    func testChildLimitAppliesInsideParent() {
        // DAY01 덱만 하루 5장
        let h = hierarchy(overrides: [coreDay1: (5, 200)])
        let cards = newCards(coreDay1, count: 30, startId: 100, startPosition: 0)
            + newCards(coreDay2, count: 30, startId: 200, startPosition: 100)
        let queue = StudyQueueBuilder.build(root: root, hierarchy: h, cards: cards, doneToday: [], now: now, dayEnd: dayEnd)
        XCTAssertEqual(queue.newCards.filter { $0 < 200 }.count, 5)
        XCTAssertEqual(queue.newCards.count, 20)
        XCTAssertEqual(Array(queue.newCards.prefix(6)), [100, 101, 102, 103, 104, 200])
    }

    func testStudyingChildIgnoresParentAboveIt() {
        // 루트 한도 0이어도 DAY01을 직접 공부하면 DAY01→01.핵심 경로만 본다.
        let h = hierarchy(overrides: [root: (0, 0)])
        let cards = newCards(coreDay1, count: 30, startId: 100, startPosition: 0)
        let queue = StudyQueueBuilder.build(root: coreDay1, hierarchy: h, cards: cards, doneToday: [], now: now, dayEnd: dayEnd)
        XCTAssertEqual(queue.counts.newCount, 20)
        let rootQueue = StudyQueueBuilder.build(root: root, hierarchy: h, cards: cards, doneToday: [], now: now, dayEnd: dayEnd)
        XCTAssertEqual(rootQueue.counts.newCount, 0)
    }

    func testDoneTodayReducesLimitsAlongPath() {
        let cards = newCards(coreDay1, count: 30, startId: 100, startPosition: 0)
            + newCards(basicDay1, count: 30, startId: 300, startPosition: 200)
        // 오늘 DAY01(핵심)에서 새 카드 15장, 복습 3장을 했다.
        let done = Array(repeating: DoneReview(deckId: coreDay1, stateBefore: .new), count: 15)
            + Array(repeating: DoneReview(deckId: coreDay1, stateBefore: .review), count: 3)
            + [DoneReview(deckId: coreDay1, stateBefore: .learning)]
        let h = hierarchy()
        let rootQueue = StudyQueueBuilder.build(root: root, hierarchy: h, cards: cards, doneToday: done, now: now, dayEnd: dayEnd)
        XCTAssertEqual(rootQueue.counts.newCount, 5, "루트 한도 20 - 15")
        let basicQueue = StudyQueueBuilder.build(root: basic, hierarchy: h, cards: cards, doneToday: done, now: now, dayEnd: dayEnd)
        XCTAssertEqual(basicQueue.counts.newCount, 20, "형제 덱 기록은 세지 않는다")
        let day1Queue = StudyQueueBuilder.build(root: coreDay1, hierarchy: h, cards: cards, doneToday: done, now: now, dayEnd: dayEnd)
        XCTAssertEqual(day1Queue.counts.newCount, 5)
    }

    func testReviewLimitAndDueWindow() {
        let h = hierarchy(overrides: [core: (20, 2)])
        let cards = [
            QueueCard(id: 1, deckId: coreDay1, state: .review, due: now.addingTimeInterval(-86_400 * 3)), // 밀린 카드
            QueueCard(id: 2, deckId: coreDay1, state: .review, due: now.addingTimeInterval(-60)),
            QueueCard(id: 3, deckId: coreDay2, state: .review, due: now.addingTimeInterval(3600)), // 오늘 안
            QueueCard(id: 4, deckId: basicDay1, state: .review, due: dayEnd.addingTimeInterval(-1)),
            QueueCard(id: 5, deckId: basicDay1, state: .review, due: dayEnd), // 다음 날
            QueueCard(id: 6, deckId: basicDay1, state: .review, due: now, isSuspended: true),
        ]
        let queue = StudyQueueBuilder.build(root: root, hierarchy: h, cards: cards, doneToday: [], now: now, dayEnd: dayEnd)
        XCTAssertEqual(queue.reviews, [1, 2, 4], "01.핵심 복습 한도 2 → id 3은 빠진다")
    }

    func testNewStepsTakePriorityAtDeadline() throws {
        let fsrs = SchedulerFactory.makeFSRS()
        for (rating, seconds) in [(Rating.again, 60.0), (.hard, 360.0)] {
            let item = try ReviewScheduling.answer(card: Card(due: now), rating: rating, answeredAt: now, fsrs: fsrs)
            XCTAssertEqual(item.card.due, now.addingTimeInterval(seconds))
            let cards = [
                QueueCard(id: 1, deckId: coreDay1, state: .learning, due: now.addingTimeInterval(-60)),
                QueueCard(id: 4, deckId: coreDay1, state: .relearning, due: now.addingTimeInterval(30)),
                QueueCard(id: 2, deckId: coreDay2, state: item.card.state, due: item.card.due),
                QueueCard(id: 3, deckId: coreDay2, state: .new, due: now),
            ]
            func queue(_ offset: Double, start: Date? = nil) -> StudyQueue {
                StudyQueueBuilder.build(root: root, hierarchy: hierarchy(), cards: cards,
                    doneToday: [DoneReview(deckId: coreDay2, stateBefore: .new, cardId: 2)],
                    now: now.addingTimeInterval(offset), dayEnd: dayEnd, sessionStart: start)
            }
            XCTAssertEqual(queue(seconds - 0.1, start: now).nextCardId, 4)
            XCTAssertEqual(queue(seconds, start: now).learningDue, [2, 4, 1])
            XCTAssertEqual(queue(seconds + 1).nextCardId, 2)
        }
    }

    func testQueuePriorityAndWaiting() {
        let cards = [
            QueueCard(id: 10, deckId: coreDay1, state: .new, due: now, newPosition: 0),
            QueueCard(id: 20, deckId: coreDay1, state: .review, due: now.addingTimeInterval(-100)),
            QueueCard(id: 30, deckId: coreDay1, state: .learning, due: now.addingTimeInterval(-5)),
            QueueCard(id: 31, deckId: coreDay1, state: .relearning, due: now.addingTimeInterval(-50)),
            QueueCard(id: 40, deckId: coreDay1, state: .learning, due: now.addingTimeInterval(600)),   // 20분 이내
            QueueCard(id: 50, deckId: coreDay1, state: .learning, due: now.addingTimeInterval(3600)),  // 나중
        ]
        let queue = StudyQueueBuilder.build(root: root, hierarchy: hierarchy(), cards: cards, doneToday: [], now: now, dayEnd: dayEnd)
        XCTAssertEqual(queue.learningDue, [31, 30])
        XCTAssertEqual(queue.reviews, [20])
        XCTAssertEqual(queue.newCards, [10])
        XCTAssertEqual(queue.laterLearningDues, [cards[4].due, cards[5].due])
        XCTAssertEqual(queue.nextCardId, 31)
        XCTAssertEqual(queue.counts, DeckCounts(newCount: 1, learningCount: 2, reviewCount: 1))

        // 학습 카드만 남아도 예정 시각을 지킨다.
        let onlyLearning = StudyQueueBuilder.build(root: root, hierarchy: hierarchy(), cards: [cards[4], cards[5]], doneToday: [], now: now, dayEnd: dayEnd)
        XCTAssertNil(onlyLearning.nextCardId)

        // 나중에 볼 학습 카드뿐이면 다음 카드가 없고 대기 시각이 있다.
        let waiting = StudyQueueBuilder.build(root: root, hierarchy: hierarchy(), cards: [cards[5]], doneToday: [], now: now, dayEnd: dayEnd)
        XCTAssertNil(waiting.nextCardId)
        XCTAssertEqual(waiting.laterLearningDue, now.addingTimeInterval(3600))
    }

    /// 덱 목록용 일괄 계산은 덱마다 따로 계산한 것과 같아야 한다.
    func testBuildAllMatchesBuild() {
        let h = hierarchy(overrides: [coreDay1: (5, 1), basic: (3, 200)])
        let cards = newCards(coreDay1, count: 30, startId: 100, startPosition: 50)
            + newCards(coreDay2, count: 30, startId: 200, startPosition: 0)
            + newCards(basicDay1, count: 30, startId: 300, startPosition: 25)
            + [
                QueueCard(id: 1, deckId: coreDay1, state: .review, due: now.addingTimeInterval(-86_400)),
                QueueCard(id: 2, deckId: coreDay1, state: .review, due: now.addingTimeInterval(-60)),
                QueueCard(id: 3, deckId: basicDay1, state: .review, due: now.addingTimeInterval(60)),
                QueueCard(id: 4, deckId: coreDay2, state: .learning, due: now.addingTimeInterval(-10)),
                QueueCard(id: 5, deckId: basicDay1, state: .relearning, due: now.addingTimeInterval(600)),
                QueueCard(id: 6, deckId: coreDay2, state: .learning, due: now.addingTimeInterval(3 * 3600)),
                QueueCard(id: 7, deckId: coreDay1, state: .review, due: now, isSuspended: true),
            ]
        let done = [DoneReview(deckId: coreDay1, stateBefore: .new), DoneReview(deckId: basicDay1, stateBefore: .review)]
        let all = [root, core, basic, coreDay1, coreDay2, basicDay1]
        let batched = StudyQueueBuilder.buildAll(roots: all, hierarchy: h, cards: cards.shuffled(), doneToday: done, now: now, dayEnd: dayEnd)
        XCTAssertEqual(batched.count, all.count)
        for id in all {
            let single = StudyQueueBuilder.build(root: id, hierarchy: h, cards: cards, doneToday: done, now: now, dayEnd: dayEnd)
            XCTAssertEqual(batched[id], single, "덱 \(id)")
        }
    }

    func testForecastAndBadge() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Seoul")!
        let studyDay = StudyDay(calendar: calendar)
        let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 2, hour: 8))!
        let today4 = studyDay.start(of: now)
        let cards = newCards(coreDay1, count: 30, startId: 100, startPosition: 0) + [
            QueueCard(id: 1, deckId: coreDay1, state: .review, due: today4.addingTimeInterval(-86_400)),   // 밀림
            QueueCard(id: 2, deckId: coreDay2, state: .review, due: today4.addingTimeInterval(20 * 3600)), // 오늘 밤
            QueueCard(id: 3, deckId: basicDay1, state: .review, due: today4.addingTimeInterval(86_400 + 3600)), // 내일
            QueueCard(id: 4, deckId: basicDay1, state: .learning, due: now.addingTimeInterval(-10)),
        ]
        let done = Array(repeating: DoneReview(deckId: coreDay1, stateBefore: .new), count: 8)
        let forecast = StudyForecast.forecast(hierarchy: hierarchy(), cards: cards, doneToday: done, now: now, studyDay: studyDay, days: 3)
        XCTAssertEqual(forecast.map(\.reviewCount), [2, 3, 3])
        XCTAssertEqual(forecast.map(\.newCount), [12, 20, 20], "오늘 한 개수는 오늘에만 반영")
        XCTAssertEqual(forecast[1].dayStart, today4.addingTimeInterval(86_400))

        let badge = StudyForecast.dueNowCount(hierarchy: hierarchy(), cards: cards, doneToday: done, now: now, studyDay: studyDay)
        XCTAssertEqual(badge, 12 + 2 + 1)
    }
}

final class IntervalFormatterTests: XCTestCase {
    func testFormats() {
        XCTAssertEqual(IntervalFormatter.string(seconds: 20), "1분")
        XCTAssertEqual(IntervalFormatter.string(seconds: 600), "10분")
        XCTAssertEqual(IntervalFormatter.string(seconds: 3 * 3600), "3시간")
        XCTAssertEqual(IntervalFormatter.string(seconds: 86_400 * 3), "3일")
        XCTAssertEqual(IntervalFormatter.string(seconds: 86_400 * 29), "29일")
        XCTAssertEqual(IntervalFormatter.string(seconds: 86_400 * 45), "1.5개월")
        XCTAssertEqual(IntervalFormatter.string(seconds: 86_400 * 365 * 2), "2.0년")
    }
}

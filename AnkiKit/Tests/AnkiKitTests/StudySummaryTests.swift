import XCTest
import FSRS
@testable import AnkiKit

final class StudySummaryTests: XCTestCase {
    var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Seoul")!
        return calendar
    }()
    lazy var studyDay = StudyDay(rolloverHour: 4, calendar: calendar)

    func at(_ day: Int, _ hour: Int, _ minute: Int = 0, _ second: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute, second: second))!
    }

    // ETS(DAY) → 01.핵심 → DAY01, DAY02 / 다른 덱
    let ets: Int64 = 1, core: Int64 = 2, day1: Int64 = 3, day2: Int64 = 4, other: Int64 = 9

    func hierarchy(newLimit: Int = 20, reviewLimit: Int = 200) -> DeckHierarchy {
        DeckHierarchy(decks: [
            QueueDeck(id: ets, name: "ETS(DAY)", newCardsPerDay: newLimit, reviewsPerDay: reviewLimit),
            QueueDeck(id: core, name: "ETS(DAY)::01.핵심", newCardsPerDay: newLimit, reviewsPerDay: reviewLimit),
            QueueDeck(id: day1, name: "ETS(DAY)::01.핵심::DAY01", newCardsPerDay: newLimit, reviewsPerDay: reviewLimit),
            QueueDeck(id: day2, name: "ETS(DAY)::01.핵심::DAY02", newCardsPerDay: newLimit, reviewsPerDay: reviewLimit),
            QueueDeck(id: other, name: "다른 덱", newCardsPerDay: newLimit, reviewsPerDay: reviewLimit),
        ])
    }

    func news(_ deck: Int64, _ count: Int, from id: Int64, now: Date) -> [QueueCard] {
        (0..<count).map { QueueCard(id: id + Int64($0), deckId: deck, state: .new, due: now, newPosition: Int(id) + $0) }
    }

    func overall(_ cards: [QueueCard], now: Date, done: [DoneReview] = [], hierarchy h: DeckHierarchy? = nil) -> StudySummary {
        StudySummaryBuilder.overall(hierarchy: h ?? hierarchy(), cards: cards, doneToday: done, now: now, studyDay: studyDay)
    }

    // MARK: 지금 볼 카드가 있는 경우

    func test_지금_볼_카드가_있으면_복습_학습_새카드를_구분해_센다() {
        let now = at(2, 20)
        let cards = news(day1, 30, from: 100, now: now) + [
            QueueCard(id: 1, deckId: day1, state: .review, due: at(1, 9)),          // 밀린 복습
            QueueCard(id: 2, deckId: day2, state: .review, due: at(2, 23)),         // 오늘 밤 복습
            QueueCard(id: 3, deckId: day2, state: .learning, due: at(2, 19, 50)),   // 이미 due인 학습
        ]
        let summary = overall(cards, now: now)
        XCTAssertEqual(summary.status, .available)
        XCTAssertEqual(summary.current, DeckCounts(newCount: 20, learningCount: 1, reviewCount: 2))
        XCTAssertEqual(summary.availableDeckIds, [ets])
        XCTAssertEqual(StudySummaryText.counts(summary.current), "복습 2장 · 학습 중 1장 · 새 카드 20장")
    }

    func test_요약의_지금_볼_카드_수는_현재_큐와_같다() {
        let now = at(2, 20)
        let cards = news(day1, 30, from: 100, now: now) + [
            QueueCard(id: 1, deckId: day1, state: .review, due: at(2, 10)),
            QueueCard(id: 2, deckId: day2, state: .learning, due: at(2, 20, 10)),
        ]
        let queue = StudyQueueBuilder.build(root: ets, hierarchy: hierarchy(), cards: cards, doneToday: [], now: now, dayEnd: studyDay.end(of: now))
        XCTAssertEqual(overall(cards, now: now).current, queue.counts)
    }

    func test_0장인_항목은_문구에서_뺀다() {
        XCTAssertEqual(StudySummaryText.counts(DeckCounts(newCount: 20)), "새 카드 20장")
        XCTAssertEqual(StudySummaryText.counts(DeckCounts(newCount: 0, learningCount: 2, reviewCount: 12)), "복습 12장 · 학습 중 2장")
    }

    func test_지금_볼_카드가_있는_최상위_덱이_여러_개면_모두_알려준다() {
        let now = at(2, 20)
        let both = overall(news(day1, 3, from: 100, now: now) + news(other, 2, from: 200, now: now), now: now)
        XCTAssertEqual(both.availableDeckIds, [ets, other])
        XCTAssertEqual(both.current.newCount, 5)

        let onlyOther = overall(news(other, 2, from: 200, now: now), now: now)
        XCTAssertEqual(onlyOther.availableDeckIds, [other])
    }

    func test_덱별_한도로_못_보는_카드는_지금_볼_카드에_세지_않는다() {
        let now = at(2, 20)
        let done = Array(repeating: DoneReview(deckId: day1, stateBefore: .new), count: 20)
        let summary = overall(news(day1, 30, from: 100, now: now), now: now, done: done)
        XCTAssertEqual(summary.status, .done)
        XCTAssertEqual(summary.current.total, 0)
    }

    // MARK: 학습 대기

    func test_지금_볼_카드가_없고_오늘_학습_카드가_남으면_가장_가까운_시각과_장수를_알려준다() throws {
        let now = at(2, 20)
        let cards = [
            QueueCard(id: 1, deckId: day1, state: .learning, due: at(2, 21, 0, 30)),
            QueueCard(id: 2, deckId: day2, state: .relearning, due: at(2, 21, 0, 50)),
            QueueCard(id: 3, deckId: day2, state: .learning, due: at(2, 21, 10)),
        ]
        let summary = overall(cards, now: now)
        XCTAssertEqual(summary.status, .waiting)
        // 21:00:30 − 20분 = 20:40:30 → 분 단위 올림 20:41. 그때 큐에 들어오는 카드는 21:01까지 due인 2장
        XCTAssertEqual(summary.nextLearning, .init(availableAt: at(2, 20, 41), count: 2))
        let next = try XCTUnwrap(summary.nextLearning)
        XCTAssertEqual(StudySummaryText.nextLearning(next, calendar: calendar), "오후 8시 41분에 2장 다시 보기")
        XCTAssertEqual(summary.refreshAt, at(2, 20, 41))
    }

    func test_복습_화면의_덱_요약은_그_덱과_하위_덱만_센다() {
        let now = at(2, 20)
        let cards = [
            QueueCard(id: 1, deckId: day1, state: .learning, due: at(2, 21)),
            QueueCard(id: 2, deckId: day2, state: .learning, due: at(2, 20, 50)),
            QueueCard(id: 3, deckId: other, state: .new, due: now),
        ]
        let summary = StudySummaryBuilder.deck(day1, hierarchy: hierarchy(), cards: cards, doneToday: [], now: now, studyDay: studyDay)
        XCTAssertEqual(summary.status, .waiting)
        XCTAssertEqual(summary.nextLearning, .init(availableAt: at(2, 20, 40), count: 1))
        XCTAssertEqual(summary.current.total, 0)
    }

    // MARK: 20분 앞당김 경계

    func test_20분_이내_학습_카드는_지금_볼_카드로_세고_다음_학습에는_넣지_않는다() {
        let now = at(2, 20)
        let exactly20 = QueueCard(id: 1, deckId: day1, state: .learning, due: now.addingTimeInterval(20 * 60))
        let after20 = QueueCard(id: 2, deckId: day1, state: .learning, due: now.addingTimeInterval(20 * 60 + 1))

        let onlyNear = overall([exactly20], now: now)
        XCTAssertEqual(onlyNear.status, .available)
        XCTAssertEqual(onlyNear.current.learningCount, 1)
        XCTAssertNil(onlyNear.nextLearning)

        let onlyFar = overall([after20], now: now)
        XCTAssertEqual(onlyFar.status, .waiting)
        XCTAssertEqual(onlyFar.current.total, 0)
        XCTAssertEqual(onlyFar.nextLearning?.count, 1)

        // 둘 다 있으면 같은 카드를 두 번 세지 않는다.
        let both = overall([exactly20, after20], now: now)
        XCTAssertEqual(both.status, .available)
        XCTAssertEqual(both.current.learningCount, 1)
        XCTAssertEqual(both.nextLearning?.count, 1)
    }

    // MARK: 오늘 완료

    func test_오늘_볼_카드와_학습_일정이_없으면_오늘_공부_완료와_내일_복습_수를_알려준다() {
        let now = at(2, 22)
        let cards = (0..<12).map { QueueCard(id: Int64($0), deckId: day1, state: .review, due: at(3, 9)) }
            + [QueueCard(id: 50, deckId: day1, state: .review, due: at(4, 9))] // 모레
        let summary = overall(cards, now: now)
        XCTAssertEqual(summary.status, .done)
        XCTAssertNil(summary.nextLearning)
        XCTAssertEqual(summary.tomorrowReviewCount, 12)
        XCTAssertEqual(StudySummaryText.tomorrow(summary), "내일 복습 12장 예정")
        XCTAssertEqual(summary.refreshAt, at(3, 4), "학습일이 바뀌는 새벽 4시에 다시 계산")
    }

    func test_내일_복습이_없으면_오늘_공부_완료만_보여준다() {
        let summary = overall([QueueCard(id: 1, deckId: day1, state: .review, due: at(9, 9))], now: at(2, 22))
        XCTAssertEqual(summary.status, .done)
        XCTAssertEqual(summary.tomorrowReviewCount, 0)
        XCTAssertNil(StudySummaryText.tomorrow(summary))
    }

    // MARK: 빈 덱

    func test_가져온_덱이_없으면_가져오기_안내_상태다() {
        let summary = StudySummaryBuilder.overall(hierarchy: DeckHierarchy(decks: []), cards: [], doneToday: [], now: at(2, 20), studyDay: studyDay)
        XCTAssertEqual(summary.status, .noDecks)
    }

    // MARK: 일시정지 카드

    func test_일시정지_카드는_지금_볼_카드_다음_학습_내일_복습_어디에도_세지_않는다() {
        let now = at(2, 20)
        let cards = [
            QueueCard(id: 1, deckId: day1, state: .new, due: now, isSuspended: true),
            QueueCard(id: 2, deckId: day1, state: .review, due: at(2, 10), isSuspended: true),
            QueueCard(id: 3, deckId: day1, state: .learning, due: at(2, 19), isSuspended: true),
            QueueCard(id: 4, deckId: day1, state: .learning, due: at(2, 23), isSuspended: true),
            QueueCard(id: 5, deckId: day1, state: .review, due: at(3, 10), isSuspended: true),
        ]
        let summary = overall(cards, now: now)
        XCTAssertEqual(summary.status, .done)
        XCTAssertEqual(summary.current.total, 0)
        XCTAssertNil(summary.nextLearning)
        XCTAssertEqual(summary.tomorrowReviewCount, 0)
    }

    // MARK: 새벽 4시 전후

    func test_새벽_4시_전에는_다음_학습일_복습을_내일로_세고_4시가_지나면_지금_볼_카드로_센다() {
        let review = QueueCard(id: 1, deckId: day1, state: .review, due: at(3, 9))

        let before = overall([review], now: at(3, 3, 59))
        XCTAssertEqual(before.status, .done)
        XCTAssertEqual(before.tomorrowReviewCount, 1)
        XCTAssertEqual(before.refreshAt, at(3, 4))

        let after = overall([review], now: at(3, 4, 0))
        XCTAssertEqual(after.status, .available)
        XCTAssertEqual(after.current.reviewCount, 1)
    }

    func test_학습일이_끝난_뒤에_due인_학습_카드는_오늘_다음_학습에_넣지_않는다() {
        let now = at(3, 3, 0)
        let learning = QueueCard(id: 1, deckId: day1, state: .learning, due: at(3, 4, 30))
        let summary = overall([learning], now: now)
        XCTAssertEqual(summary.status, .done)
        XCTAssertNil(summary.nextLearning)

        let sameDay = overall([QueueCard(id: 1, deckId: day1, state: .learning, due: at(3, 3, 50))], now: now)
        XCTAssertEqual(sameDay.status, .waiting)
        XCTAssertEqual(sameDay.nextLearning?.availableAt, at(3, 3, 30))
    }

    // MARK: 문구

    func test_시각은_오전_오후와_분을_한국어로_보여준다() {
        XCTAssertEqual(StudySummaryText.time(at(2, 20, 40), calendar: calendar), "오후 8시 40분")
        XCTAssertEqual(StudySummaryText.time(at(2, 21), calendar: calendar), "오후 9시")
        XCTAssertEqual(StudySummaryText.time(at(3, 0, 5), calendar: calendar), "오전 12시 5분")
        XCTAssertEqual(StudySummaryText.time(at(2, 12, 30), calendar: calendar), "오후 12시 30분")
        XCTAssertEqual(StudySummaryText.time(at(2, 9, 0), calendar: calendar), "오전 9시")
    }

    // MARK: 덱 총 카드 수

    func test_덱_총_카드_수는_하위_덱과_일시정지_카드를_포함한다() {
        let now = at(2, 20)
        let cards = news(day1, 3, from: 100, now: now)
            + [QueueCard(id: 1, deckId: day2, state: .review, due: now, isSuspended: true),
               QueueCard(id: 2, deckId: other, state: .new, due: now)]
        let totals = DeckCardTotals.totals(hierarchy: hierarchy(), cards: cards)
        XCTAssertEqual(totals[day1], 3)
        XCTAssertEqual(totals[day2], 1)
        XCTAssertEqual(totals[core], 4)
        XCTAssertEqual(totals[ets], 4)
        XCTAssertEqual(totals[other], 1)
    }
}

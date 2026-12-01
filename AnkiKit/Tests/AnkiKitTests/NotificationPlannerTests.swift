import XCTest
import FSRS
@testable import AnkiKit

final class NotificationPlannerTests: XCTestCase {
    var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Seoul")!
        return calendar
    }()
    lazy var studyDay = StudyDay(rolloverHour: 4, calendar: calendar)

    func date(_ d: Int, _ h: Int, _ m: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: d, hour: h, minute: m))!
    }

    let hierarchy = DeckHierarchy(decks: [
        QueueDeck(id: 1, name: "ETS(DAY)", newCardsPerDay: 20, reviewsPerDay: 200),
        QueueDeck(id: 2, name: "ETS(DAY)::DAY01", newCardsPerDay: 20, reviewsPerDay: 200),
        QueueDeck(id: 3, name: "다른 덱", newCardsPerDay: 5, reviewsPerDay: 200),
    ])

    func testDailyNotificationsAtSetTimeWithCountsAndBadge() {
        let now = date(2, 8)
        let cards = (0..<30).map { QueueCard(id: Int64($0), deckId: 2, state: .new, due: now, newPosition: $0) }
            + (0..<3).map { QueueCard(id: 100 + Int64($0), deckId: 3, state: .new, due: now, newPosition: $0) }
            + [
                QueueCard(id: 200, deckId: 2, state: .review, due: date(1, 4)),   // 밀린 카드
                QueueCard(id: 201, deckId: 2, state: .review, due: date(3, 2)),   // 3일 새벽 2시 → 2일 학습일
                QueueCard(id: 202, deckId: 3, state: .review, due: date(4, 10)),  // 4일
            ]
        let plans = NotificationPlanner.plan(
            hierarchy: hierarchy, cards: cards, doneToday: [], now: now, studyDay: studyDay, notificationMinutes: 9 * 60
        )
        let daily = plans.filter { $0.kind == .daily }
        XCTAssertEqual(daily.count, 7)
        XCTAssertEqual(daily.map(\.fireDate), (2...8).map { date($0, 9) })
        // 최상위 덱 두 개(ETS 20 + 다른 덱 3)를 합친다.
        XCTAssertEqual(daily[0].body, "복습 2장 · 새 카드 23장")
        XCTAssertEqual(daily[0].badge, 25)
        XCTAssertEqual(daily[2].reviewCount, 3)
        XCTAssertEqual(daily[0].identifier, "daily-2026-12-02")
        XCTAssertTrue(plans.allSatisfy { $0.kind != .learning })
    }

    func testSkipsPastTimeTodayAndEmptyDays() {
        let now = date(2, 10) // 오늘 9시는 이미 지남
        let cards = [QueueCard(id: 1, deckId: 2, state: .review, due: date(4, 12))]
        let plans = NotificationPlanner.plan(
            hierarchy: hierarchy, cards: cards, doneToday: [], now: now, studyDay: studyDay, notificationMinutes: 9 * 60
        )
        // 2일: 지남, 3일: 0장, 4일부터: 복습 1장 (밀린 카드로 계속 포함)
        XCTAssertEqual(plans.map(\.fireDate), (4...8).map { date($0, 9) })
        XCTAssertEqual(plans.first?.body, "복습 1장 · 새 카드 0장")
    }

    func testDoneTodayOnlyAffectsToday() {
        let now = date(2, 6)
        let cards = (0..<30).map { QueueCard(id: Int64($0), deckId: 2, state: .new, due: now, newPosition: $0) }
        let done = Array(repeating: DoneReview(deckId: 2, stateBefore: .new), count: 20)
        let plans = NotificationPlanner.plan(
            hierarchy: hierarchy, cards: cards, doneToday: done, now: now, studyDay: studyDay, notificationMinutes: 9 * 60, days: 3
        )
        // 오늘 20장을 다 해서 오늘 알림은 건너뛰고, 내일부터 다시 20장
        XCTAssertEqual(plans.map(\.fireDate), [date(3, 9), date(4, 9)])
        XCTAssertEqual(plans.map(\.newCount), [20, 20])
    }

    func testNotificationTimeBeforeRolloverBelongsToNextCalendarDay() {
        let now = date(2, 8)
        let cards = [QueueCard(id: 1, deckId: 2, state: .review, due: date(1, 12))]
        let plans = NotificationPlanner.plan(
            hierarchy: hierarchy, cards: cards, doneToday: [], now: now, studyDay: studyDay, notificationMinutes: 2 * 60, days: 2
        )
        // 새벽 2시 알림은 3일 02:00(2일 학습일), 4일 02:00(3일 학습일)
        XCTAssertEqual(plans.map(\.fireDate), [date(3, 2), date(4, 2)])
    }

    func testLearningCardNotification() {
        let now = date(2, 20)
        let cards = [
            QueueCard(id: 1, deckId: 2, state: .learning, due: date(2, 20, 40)),
            QueueCard(id: 2, deckId: 2, state: .relearning, due: date(2, 21)),
            QueueCard(id: 3, deckId: 2, state: .learning, due: date(3, 5)), // 다음 학습일
            QueueCard(id: 4, deckId: 2, state: .learning, due: date(2, 19)), // 이미 due
        ]
        let plans = NotificationPlanner.plan(
            hierarchy: hierarchy, cards: cards, doneToday: [], now: now, studyDay: studyDay, notificationMinutes: 9 * 60, days: 1
        )
        let learning = try? XCTUnwrap(plans.first { $0.kind == .learning })
        XCTAssertEqual(learning?.fireDate, date(2, 20, 40))
        XCTAssertEqual(learning?.identifier, "learning")
        // 그 시각에 볼 수 있는 카드: id 4(이미 due), 1(due), 2(20분 이내) = 3
        XCTAssertEqual(learning?.badge, 3)
    }
}

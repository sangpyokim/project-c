import XCTest
import FSRS
@testable import AnkiKit

final class StudyProgressTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let hierarchy = DeckHierarchy(decks: [
        QueueDeck(id: 1, name: "ETS(DAY)", newCardsPerDay: 70, reviewsPerDay: 9999),
        QueueDeck(id: 2, name: "ETS(DAY)::01.핵심", newCardsPerDay: 9999, reviewsPerDay: 9999),
        QueueDeck(id: 3, name: "ETS(DAY)::01.핵심::DAY01", newCardsPerDay: 9999, reviewsPerDay: 9999),
        QueueDeck(id: 4, name: "ETS(DAY)::01.핵심::DAY02", newCardsPerDay: 9999, reviewsPerDay: 9999),
    ])

    func card(_ id: Int64, _ deck: Int64, _ state: CardState, suspended: Bool = false) -> QueueCard {
        QueueCard(id: id, deckId: deck, state: state, due: now, isSuspended: suspended)
    }

    func test_진도는_한_번이라도_공부한_카드_수와_전체_카드_수다() {
        let cards = [
            card(1, 3, .new), card(2, 3, .learning), card(3, 3, .review), card(4, 3, .relearning),
            card(5, 4, .new), card(6, 4, .review, suspended: true),
        ]
        let overall = StudyProgress.overall(cards: cards)
        XCTAssertEqual(overall, StudyProgress(studied: 4, total: 6))
        XCTAssertEqual(overall.fraction, 4.0 / 6.0, accuracy: 1e-9)

        let decks = StudyProgress.perDeck(hierarchy: hierarchy, cards: cards)
        XCTAssertEqual(decks[3], StudyProgress(studied: 3, total: 4))
        XCTAssertEqual(decks[4], StudyProgress(studied: 1, total: 2), "일시정지 카드도 센다")
        XCTAssertEqual(decks[2], StudyProgress(studied: 4, total: 6), "하위 덱을 합친다")
        XCTAssertEqual(decks[1], StudyProgress(studied: 4, total: 6))
    }

    func test_카드가_없으면_진도는_0이다() {
        XCTAssertEqual(StudyProgress.overall(cards: []).fraction, 0)
        XCTAssertEqual(StudyProgress.perDeck(hierarchy: hierarchy, cards: [])[1], StudyProgress(studied: 0, total: 0))
    }

    func test_오늘_공부량은_같은_카드를_여러_번_봐도_한_장으로_센다() {
        let done = [
            DoneReview(deckId: 3, stateBefore: .new, cardId: 1),       // 새 카드 처음
            DoneReview(deckId: 3, stateBefore: .learning, cardId: 1),  // 10분 뒤 같은 카드
            DoneReview(deckId: 3, stateBefore: .learning, cardId: 1),
            DoneReview(deckId: 3, stateBefore: .new, cardId: 2),
            DoneReview(deckId: 4, stateBefore: .review, cardId: 9),    // 복습 → 틀려서 재학습
            DoneReview(deckId: 4, stateBefore: .relearning, cardId: 9),
            DoneReview(deckId: 4, stateBefore: .learning, cardId: 20), // 어제 배우던 카드
        ]
        XCTAssertEqual(TodayStudyStats.from(done), TodayStudyStats(cards: 4, newCards: 2, reviews: 1))
    }

    func test_오늘_공부량_문구() {
        XCTAssertEqual(StudyProgressText.today(TodayStudyStats(cards: 85, newCards: 70, reviews: 15)), "오늘 85장 공부")
        XCTAssertEqual(StudyProgressText.today(TodayStudyStats(cards: 0, newCards: 0, reviews: 0)), "오늘은 아직 공부 전")
        XCTAssertEqual(StudyProgressText.todayBreakdown(TodayStudyStats(cards: 85, newCards: 70, reviews: 15)), "새 카드 70 · 복습 15")
        XCTAssertEqual(StudyProgressText.todayBreakdown(TodayStudyStats(cards: 70, newCards: 70, reviews: 0)), "새 카드 70")
        XCTAssertEqual(StudyProgressText.todayBreakdown(TodayStudyStats(cards: 0, newCards: 0, reviews: 0)), "")
    }

    func test_전체_진도_문구는_천_단위_쉼표와_퍼센트를_보여준다() {
        XCTAssertEqual(StudyProgressText.overall(StudyProgress(studied: 420, total: 3155)), "420 / 3,155장 · 13%")
        XCTAssertEqual(StudyProgressText.overall(StudyProgress(studied: 3155, total: 3155)), "3,155 / 3,155장 · 100%")
        XCTAssertEqual(StudyProgressText.overall(StudyProgress(studied: 0, total: 3155)), "0 / 3,155장 · 0%")
        XCTAssertEqual(StudyProgressText.overall(StudyProgress(studied: 10, total: 3155)), "10 / 3,155장 · 1% 미만")
        XCTAssertEqual(StudyProgressText.deck(StudyProgress(studied: 12, total: 47)), "12 / 47장")
        XCTAssertEqual(StudyProgressText.deck(StudyProgress(studied: 0, total: 1662)), "0 / 1,662장")
    }
}

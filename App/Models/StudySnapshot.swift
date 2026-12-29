import Foundation
import SwiftData
import AnkiKit
import FSRS

/// 큐 계산에 필요한 데이터를 SwiftData에서 한 번에 읽어 AnkiKit 입력으로 바꾼다.
/// 카드 목록은 `QueueCardCache`에서 가져온다(매번 DB에서 다시 읽지 않는다).
struct StudySnapshot {
    let hierarchy: DeckHierarchy
    private(set) var cards: [QueueCard]
    private(set) var doneToday: [DoneReview]
    private(set) var now: Date
    let studyDay: StudyDay

    /// 이 스냅샷의 오늘 기록이 어느 학습일 것인지 (새벽 4시가 지나면 다시 읽어야 한다)
    var dayStart: Date { studyDay.start(of: now) }

    @MainActor
    static func load(context: ModelContext, settings: AppSettings = .current, now: Date = Date(), studyDay: StudyDay = .app) throws -> StudySnapshot {
        let decks = try context.fetch(FetchDescriptor<StudyDeck>())
        let queueDecks = decks.map {
            QueueDeck(
                id: $0.id,
                name: $0.name,
                newCardsPerDay: $0.newCardsPerDay ?? settings.defaultNewPerDay,
                reviewsPerDay: $0.reviewsPerDay ?? settings.defaultReviewsPerDay
            )
        }
        let cards = try QueueCardCache.shared.cards(context: context)

        let dayStart = studyDay.start(of: now)
        let recordDescriptor = FetchDescriptor<ReviewRecord>(predicate: #Predicate { record in
            record.reviewedAt >= dayStart && record.rating > 0
        })
        let done = try context.fetch(recordDescriptor).map {
            DoneReview(deckId: $0.deckId, stateBefore: $0.stateBefore, cardId: $0.cardId)
        }

        return StudySnapshot(
            hierarchy: DeckHierarchy(decks: queueDecks),
            cards: cards,
            doneToday: done,
            now: now,
            studyDay: studyDay
        )
    }

    /// 복습 세션용: DB를 다시 읽지 않고 답한 결과만 반영한다.
    /// `cards`는 고친 카드가 들어간 캐시 목록, `done`은 방금 남긴 기록.
    func applying(cards: [QueueCard], adding done: DoneReview?, now: Date) -> StudySnapshot {
        var copy = self
        copy.cards = cards
        if let done { copy.doneToday.append(done) }
        copy.now = now
        return copy
    }

    /// 되돌리기: 그 카드의 마지막 기록 하나를 뺀다.
    func applying(cards: [QueueCard], removingLastDoneFor cardId: Int64, now: Date) -> StudySnapshot {
        var copy = self
        copy.cards = cards
        if let index = copy.doneToday.lastIndex(where: { $0.cardId == cardId }) {
            copy.doneToday.remove(at: index)
        }
        copy.now = now
        return copy
    }

    /// 덱 목록용: 여러 덱의 큐를 한꺼번에 계산한다(덱마다 카드 전체를 훑지 않는다).
    func queues(for deckIds: [Int64]) -> [Int64: StudyQueue] {
        StudyQueueBuilder.buildAll(
            roots: deckIds,
            hierarchy: hierarchy,
            cards: cards,
            doneToday: doneToday,
            now: now,
            dayEnd: studyDay.end(of: now)
        )
    }

    func queue(for deckId: Int64, sessionStart: Date? = nil) -> StudyQueue {
        StudyQueueBuilder.build(
            root: deckId,
            hierarchy: hierarchy,
            cards: cards,
            doneToday: doneToday,
            now: now,
            dayEnd: studyDay.end(of: now),
            sessionStart: sessionStart
        )
    }

    /// 지금 볼 수 있는 카드 수 (최상위 덱 합계)
    var dueNowCount: Int {
        StudyForecast.dueNowCount(hierarchy: hierarchy, cards: cards, doneToday: doneToday, now: now, studyDay: studyDay)
    }

    func forecast(days: Int = 7) -> [DayForecast] {
        StudyForecast.forecast(hierarchy: hierarchy, cards: cards, doneToday: doneToday, now: now, studyDay: studyDay, days: days)
    }

    /// 덱 목록 상단 "오늘 공부" 요약 (최상위 덱 전체)
    var overallSummary: StudySummary {
        StudySummaryBuilder.overall(hierarchy: hierarchy, cards: cards, doneToday: doneToday, now: now, studyDay: studyDay)
    }

    /// 복습 화면의 대기·완료 상태에 보여줄 덱 하나의 요약
    func summary(for deckId: Int64) -> StudySummary {
        StudySummaryBuilder.deck(deckId, hierarchy: hierarchy, cards: cards, doneToday: doneToday, now: now, studyDay: studyDay)
    }

    /// 덱마다 진도: 한 번이라도 공부한 카드 / 총 카드 (하위 덱, 일시정지 카드 포함)
    var deckProgress: [Int64: StudyProgress] {
        StudyProgress.perDeck(hierarchy: hierarchy, cards: cards)
    }

    /// 전체 진도
    var overallProgress: StudyProgress {
        StudyProgress.overall(cards: cards)
    }

    /// 오늘(새벽 4시 이후) 공부량
    var todayStats: TodayStudyStats {
        TodayStudyStats.from(doneToday)
    }

    /// 오늘 안에 다시 볼 학습 카드 중 가장 빠른 due (지금 이후)
    var nextLearningDueToday: Date? {
        let end = studyDay.end(of: now)
        return cards
            .filter { ($0.state == .learning || $0.state == .relearning) && !$0.isSuspended && $0.due > now && $0.due < end }
            .map(\.due)
            .min()
    }
}

import Foundation
import SwiftData
import AnkiKit
import FSRS

/// 큐 계산에 필요한 데이터를 SwiftData에서 한 번에 읽어 AnkiKit 입력으로 바꾼다.
struct StudySnapshot {
    let hierarchy: DeckHierarchy
    let cards: [QueueCard]
    let doneToday: [DoneReview]
    let now: Date
    let studyDay: StudyDay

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
        let cards = try context.fetch(FetchDescriptor<StudyCard>()).map(\.queueCard)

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

    func queue(for deckId: Int64) -> StudyQueue {
        StudyQueueBuilder.build(
            root: deckId,
            hierarchy: hierarchy,
            cards: cards,
            doneToday: doneToday,
            now: now,
            dayEnd: studyDay.end(of: now)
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

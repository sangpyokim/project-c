import Foundation
import FSRS

/// 덱 목록 상단과 복습 화면의 대기·완료 상태에 보여줄 "오늘 공부" 요약.
public struct StudySummary: Sendable, Equatable {
    public enum Status: Sendable, Equatable {
        /// 가져온 덱이 없음
        case noDecks
        /// 지금 볼 카드가 있음
        case available
        /// 지금 볼 카드는 없고, 오늘 다시 볼 학습 카드가 남음
        case waiting
        /// 오늘 볼 카드도, 남은 학습 일정도 없음
        case done
    }

    /// 오늘 다시 볼 학습 카드 (지금 볼 카드와 겹치지 않는다)
    public struct NextLearning: Sendable, Equatable {
        /// 큐에 다시 나오는 시각 (가장 빠른 due − 20분 앞당김, 분 단위 올림)
        public var availableAt: Date
        /// 그 시각에 볼 수 있게 되는 장수
        public var count: Int

        public init(availableAt: Date, count: Int) {
            self.availableAt = availableAt
            self.count = count
        }
    }

    public var status: Status
    /// 지금 볼 카드 (현재 큐와 같은 수, 20분 이내 학습 카드 포함)
    public var current: DeckCounts
    /// 지금 볼 카드가 있는 덱 (전체 요약이면 최상위 덱들)
    public var availableDeckIds: [Int64]
    public var nextLearning: NextLearning?
    /// 내일 학습일에 예정된 복습 카드 수 (한도 반영)
    public var tomorrowReviewCount: Int
    /// 요약을 다시 계산해야 하는 시각 (대기 끝과 학습일 끝 중 빠른 시각)
    public var refreshAt: Date
}

public enum StudySummaryBuilder {
    /// 덱 목록 상단: 최상위 덱들을 합친 요약
    public static func overall(
        hierarchy: DeckHierarchy, cards: [QueueCard], doneToday: [DoneReview], now: Date, studyDay: StudyDay
    ) -> StudySummary {
        summarize(roots: hierarchy.rootIds, hierarchy: hierarchy, cards: cards, doneToday: doneToday, now: now, studyDay: studyDay)
    }

    /// 복습 화면: 덱 하나(하위 덱 포함)의 요약
    public static func deck(
        _ deckId: Int64, hierarchy: DeckHierarchy, cards: [QueueCard], doneToday: [DoneReview], now: Date, studyDay: StudyDay
    ) -> StudySummary {
        let roots = hierarchy.decks[deckId] == nil ? [] : [deckId]
        return summarize(roots: roots, hierarchy: hierarchy, cards: cards, doneToday: doneToday, now: now, studyDay: studyDay)
    }

    /// 현재 큐(StudyQueueBuilder)를 그대로 써서 덱별 한도·20분 앞당김·학습일 경계를 맞춘다.
    static func summarize(
        roots: [Int64], hierarchy: DeckHierarchy, cards: [QueueCard], doneToday: [DoneReview], now: Date, studyDay: StudyDay
    ) -> StudySummary {
        let dayEnd = studyDay.end(of: now)
        guard !roots.isEmpty else {
            return StudySummary(status: .noDecks, current: DeckCounts(), availableDeckIds: [], nextLearning: nil, tomorrowReviewCount: 0, refreshAt: dayEnd)
        }

        var current = DeckCounts()
        var availableDeckIds: [Int64] = []
        var laterDues: [Date] = []
        var tomorrowReviews = 0
        let tomorrowStart = dayEnd
        let tomorrowEnd = studyDay.end(of: tomorrowStart)

        for root in roots {
            let queue = StudyQueueBuilder.build(
                root: root, hierarchy: hierarchy, cards: cards, doneToday: doneToday, now: now, dayEnd: dayEnd
            )
            let counts = queue.counts
            current.newCount += counts.newCount
            current.learningCount += counts.learningCount
            current.reviewCount += counts.reviewCount
            if counts.total > 0 { availableDeckIds.append(root) }
            laterDues += queue.laterLearningDues

            // 내일 학습일: 오늘 한 개수는 반영하지 않는다.
            let tomorrow = StudyQueueBuilder.build(
                root: root, hierarchy: hierarchy, cards: cards, doneToday: [], now: tomorrowStart, dayEnd: tomorrowEnd
            )
            tomorrowReviews += tomorrow.reviews.count
        }

        var nextLearning: StudySummary.NextLearning?
        if let earliest = laterDues.min() {
            // 큐에 다시 나오는 시각 = due − 20분. 표시 시각이 되면 이미 볼 수 있도록 분 단위로 올린다.
            let availableAt = ceilToMinute(earliest.addingTimeInterval(-StudyQueueBuilder.learnAheadLimit))
            let cutoff = availableAt.addingTimeInterval(StudyQueueBuilder.learnAheadLimit)
            nextLearning = .init(availableAt: availableAt, count: laterDues.filter { $0 <= cutoff }.count)
        }

        let status: StudySummary.Status
        if current.total > 0 {
            status = .available
        } else if nextLearning != nil {
            status = .waiting
        } else {
            status = .done
        }

        return StudySummary(
            status: status,
            current: current,
            availableDeckIds: availableDeckIds,
            nextLearning: nextLearning,
            tomorrowReviewCount: tomorrowReviews,
            refreshAt: min(nextLearning?.availableAt ?? dayEnd, dayEnd)
        )
    }

    static func ceilToMinute(_ date: Date) -> Date {
        let seconds = date.timeIntervalSince1970
        return Date(timeIntervalSince1970: (seconds / 60).rounded(.up) * 60)
    }
}

/// 요약 문구
public enum StudySummaryText {
    /// "복습 12장 · 학습 중 2장 · 새 카드 20장" (0인 항목은 뺀다)
    public static func counts(_ counts: DeckCounts) -> String {
        var parts: [String] = []
        if counts.reviewCount > 0 { parts.append("복습 \(counts.reviewCount)장") }
        if counts.learningCount > 0 { parts.append("학습 중 \(counts.learningCount)장") }
        if counts.newCount > 0 { parts.append("새 카드 \(counts.newCount)장") }
        return parts.joined(separator: " · ")
    }

    /// "오후 8시 40분에 2장 다시 보기"
    public static func nextLearning(_ next: StudySummary.NextLearning, calendar: Calendar) -> String {
        "\(time(next.availableAt, calendar: calendar))에 \(next.count)장 다시 보기"
    }

    /// "내일 복습 12장 예정" (없으면 nil)
    public static func tomorrow(_ summary: StudySummary) -> String? {
        summary.tomorrowReviewCount > 0 ? "내일 복습 \(summary.tomorrowReviewCount)장 예정" : nil
    }

    /// "오후 8시 40분", 0분이면 "오후 9시"
    public static func time(_ date: Date, calendar: Calendar) -> String {
        let components = calendar.dateComponents([.hour, .minute], from: date)
        let hour = components.hour ?? 0
        let minute = components.minute ?? 0
        let period = hour < 12 ? "오전" : "오후"
        let hour12 = hour % 12 == 0 ? 12 : hour % 12
        return minute == 0 ? "\(period) \(hour12)시" : "\(period) \(hour12)시 \(minute)분"
    }
}

/// 덱마다 총 카드 수 (하위 덱과 일시정지 카드 포함)
public enum DeckCardTotals {
    public static func totals(hierarchy: DeckHierarchy, cards: [QueueCard]) -> [Int64: Int] {
        var own: [Int64: Int] = [:]
        for card in cards { own[card.deckId, default: 0] += 1 }
        var totals: [Int64: Int] = [:]
        for deckId in hierarchy.decks.keys { totals[deckId] = 0 }
        for (deckId, count) in own where hierarchy.decks[deckId] != nil {
            var current: Int64? = deckId
            while let id = current {
                totals[id, default: 0] += count
                current = hierarchy.parent[id]
            }
        }
        return totals
    }
}

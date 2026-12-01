import Foundation
import FSRS

/// 진도: 한 번이라도 공부한 카드 수 / 전체 카드 수
public struct StudyProgress: Sendable, Equatable {
    public var studied: Int
    public var total: Int

    public init(studied: Int, total: Int) {
        self.studied = studied
        self.total = total
    }

    public var fraction: Double { total > 0 ? Double(studied) / Double(total) : 0 }

    /// 전체 카드 진도 (일시정지 카드 포함)
    public static func overall(cards: [QueueCard]) -> StudyProgress {
        StudyProgress(studied: cards.filter { $0.state != .new }.count, total: cards.count)
    }

    /// 덱마다 진도 (하위 덱 포함)
    public static func perDeck(hierarchy: DeckHierarchy, cards: [QueueCard]) -> [Int64: StudyProgress] {
        var result: [Int64: StudyProgress] = [:]
        for deckId in hierarchy.decks.keys { result[deckId] = StudyProgress(studied: 0, total: 0) }
        for card in cards where hierarchy.decks[card.deckId] != nil {
            let studied = card.state != .new ? 1 : 0
            // 카드가 속한 덱부터 최상위 덱까지 모두 더한다.
            var current: Int64? = card.deckId
            while let id = current {
                result[id, default: StudyProgress(studied: 0, total: 0)].total += 1
                result[id]?.studied += studied
                current = hierarchy.parent[id]
            }
        }
        return result
    }
}

/// 오늘(새벽 4시 이후) 공부량
public struct TodayStudyStats: Sendable, Equatable {
    /// 오늘 답한 카드 수 (같은 카드를 여러 번 봐도 1장)
    public var cards: Int
    /// 그중 오늘 처음 본 새 카드
    public var newCards: Int
    /// 그중 복습 차례에 본 카드
    public var reviews: Int

    public init(cards: Int, newCards: Int, reviews: Int) {
        self.cards = cards
        self.newCards = newCards
        self.reviews = reviews
    }

    public static func from(_ done: [DoneReview]) -> TodayStudyStats {
        var seen = Set<Int64>()
        var anonymous = 0
        var newCards = Set<Int64>()
        var reviews = Set<Int64>()
        var anonymousNew = 0
        var anonymousReviews = 0
        for record in done {
            if let id = record.cardId {
                seen.insert(id)
                if record.stateBefore == .new { newCards.insert(id) }
                if record.stateBefore == .review { reviews.insert(id) }
            } else {
                anonymous += 1
                if record.stateBefore == .new { anonymousNew += 1 }
                if record.stateBefore == .review { anonymousReviews += 1 }
            }
        }
        return TodayStudyStats(
            cards: seen.count + anonymous,
            newCards: newCards.count + anonymousNew,
            reviews: reviews.count + anonymousReviews
        )
    }
}

public enum StudyProgressText {
    /// "오늘 85장 공부" / "오늘은 아직 공부 전"
    public static func today(_ stats: TodayStudyStats) -> String {
        stats.cards > 0 ? "오늘 \(number(stats.cards))장 공부" : "오늘은 아직 공부 전"
    }

    /// "새 카드 70 · 복습 15" (0인 항목은 뺀다)
    public static func todayBreakdown(_ stats: TodayStudyStats) -> String {
        var parts: [String] = []
        if stats.newCards > 0 { parts.append("새 카드 \(number(stats.newCards))") }
        if stats.reviews > 0 { parts.append("복습 \(number(stats.reviews))") }
        return parts.joined(separator: " · ")
    }

    /// "420 / 3,155장 · 13%"
    public static func overall(_ progress: StudyProgress) -> String {
        "\(deck(progress)) · \(percent(progress))"
    }

    /// "12 / 47장"
    public static func deck(_ progress: StudyProgress) -> String {
        "\(number(progress.studied)) / \(number(progress.total))장"
    }

    /// 버림한 정수 퍼센트. 조금이라도 했는데 1%가 안 되면 "1% 미만".
    static func percent(_ progress: StudyProgress) -> String {
        guard progress.total > 0 else { return "0%" }
        let value = progress.studied * 100 / progress.total
        if value == 0 && progress.studied > 0 { return "1% 미만" }
        return "\(value)%"
    }

    static func number(_ value: Int) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.locale = Locale(identifier: "ko_KR")
        return formatter.string(from: NSNumber(value: value)) ?? String(value)
    }
}

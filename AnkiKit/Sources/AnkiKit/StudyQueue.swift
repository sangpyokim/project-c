import Foundation
import FSRS

/// 하루의 시작 = 새벽 4시(로컬 시간).
public struct StudyDay: Sendable {
    public var rolloverHour: Int
    public var calendar: Calendar

    public init(rolloverHour: Int = 4, calendar: Calendar = .current) {
        self.rolloverHour = rolloverHour
        self.calendar = calendar
    }

    /// `date`가 속한 학습일의 시작 시각.
    public func start(of date: Date) -> Date {
        let hour = calendar.component(.hour, from: date)
        var day = calendar.startOfDay(for: date)
        if hour < rolloverHour {
            day = calendar.date(byAdding: .day, value: -1, to: day) ?? day
        }
        return calendar.date(bySettingHour: rolloverHour, minute: 0, second: 0, of: day) ?? day
    }

    /// `date`가 속한 학습일이 끝나는 시각 (= 다음 새벽 4시).
    public func end(of date: Date) -> Date {
        start(ofDay: 1, from: date)
    }

    /// 오늘(=0)부터 `offset`일 뒤 학습일의 시작 시각.
    public func start(ofDay offset: Int, from date: Date) -> Date {
        let today = start(of: date)
        let day = calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: today)) ?? today
        return calendar.date(bySettingHour: rolloverHour, minute: 0, second: 0, of: day) ?? day
    }
}

/// 큐 계산에 쓰는 덱 정보. 한도는 기본값을 반영한 실제 값.
public struct QueueDeck: Sendable, Equatable {
    public var id: Int64
    /// `부모::자식`
    public var name: String
    public var newCardsPerDay: Int
    public var reviewsPerDay: Int

    public init(id: Int64, name: String, newCardsPerDay: Int, reviewsPerDay: Int) {
        self.id = id
        self.name = name
        self.newCardsPerDay = newCardsPerDay
        self.reviewsPerDay = reviewsPerDay
    }
}

public struct QueueCard: Sendable, Equatable {
    public var id: Int64
    public var deckId: Int64
    public var state: CardState
    public var due: Date
    public var newPosition: Int
    public var isSuspended: Bool

    public init(id: Int64, deckId: Int64, state: CardState, due: Date, newPosition: Int = 0, isSuspended: Bool = false) {
        self.id = id
        self.deckId = deckId
        self.state = state
        self.due = due
        self.newPosition = newPosition
        self.isSuspended = isSuspended
    }
}

/// 오늘(새벽 4시 이후) 한 복습 기록 하나. 등급(1~4)이 있는 기록만 넘긴다.
public struct DoneReview: Sendable, Equatable {
    public var deckId: Int64
    public var stateBefore: CardState
    /// 오늘 공부량을 카드 단위로 셀 때 쓴다 (없으면 기록 단위로 센다)
    public var cardId: Int64?

    public init(deckId: Int64, stateBefore: CardState, cardId: Int64? = nil) {
        self.deckId = deckId
        self.stateBefore = stateBefore
        self.cardId = cardId
    }
}

public struct DeckCounts: Sendable, Equatable {
    public var newCount: Int
    public var learningCount: Int
    public var reviewCount: Int

    public init(newCount: Int = 0, learningCount: Int = 0, reviewCount: Int = 0) {
        self.newCount = newCount
        self.learningCount = learningCount
        self.reviewCount = reviewCount
    }

    public var total: Int { newCount + learningCount + reviewCount }
}

/// 덱 이름으로 만든 계층 구조.
public struct DeckHierarchy: Sendable {
    public let decks: [Int64: QueueDeck]
    public let parent: [Int64: Int64]
    private let idByName: [String: Int64]

    public init(decks: [QueueDeck]) {
        var byId: [Int64: QueueDeck] = [:]
        var byName: [String: Int64] = [:]
        for deck in decks {
            byId[deck.id] = deck
            byName[deck.name] = deck.id
        }
        var parent: [Int64: Int64] = [:]
        for deck in decks {
            var components = deck.name.components(separatedBy: "::")
            // 바로 위 덱이 없으면 그 위 조상을 찾는다.
            while components.count > 1 {
                components.removeLast()
                if let parentId = byName[components.joined(separator: "::")] {
                    parent[deck.id] = parentId
                    break
                }
            }
        }
        self.decks = byId
        self.parent = parent
        self.idByName = byName
    }

    public var rootIds: [Int64] {
        decks.values.filter { parent[$0.id] == nil }.sorted { $0.name < $1.name }.map(\.id)
    }

    public func children(of id: Int64) -> [Int64] {
        parent.filter { $0.value == id }.map(\.key).sorted { (decks[$0]?.name ?? "") < (decks[$1]?.name ?? "") }
    }

    /// `deckId`에서 위로 올라가며 `root`까지의 경로 (deckId, …, root). root 아래가 아니면 nil.
    public func path(from deckId: Int64, upTo root: Int64) -> [Int64]? {
        var path: [Int64] = []
        var current: Int64? = deckId
        while let id = current {
            path.append(id)
            if id == root { return path }
            current = parent[id]
        }
        return nil
    }

    /// `id`와 모든 하위 덱.
    public func subtree(of id: Int64) -> Set<Int64> {
        var result: Set<Int64> = [id]
        var changed = true
        while changed {
            changed = false
            for (child, parentId) in parent where result.contains(parentId) && !result.contains(child) {
                result.insert(child)
                changed = true
            }
        }
        return result
    }
}

/// 덱 하나를 공부할 때의 큐.
public struct StudyQueue: Sendable, Equatable {
    /// 지금(due <= now) 볼 학습/재학습 카드
    public var learningDue: [Int64]
    /// 다음 새벽 4시 전에 due인 복습 카드 (한도 반영)
    public var reviews: [Int64]
    /// 새 카드 (한도 반영, 새 카드 순서대로)
    public var newCards: [Int64]
    /// 20분 이내에 due가 되는 학습 카드. 다른 카드가 없을 때 앞당겨 보여준다.
    public var learnAhead: [Int64]
    /// 그보다 나중(오늘 학습일 안)에 다시 볼 학습 카드들의 due (오름차순).
    /// 20분 이내 카드(learnAhead)와 겹치지 않는다.
    public var laterLearningDues: [Date]

    /// 그중 가장 빠른 due
    public var laterLearningDue: Date? { laterLearningDues.first }

    public var counts: DeckCounts {
        DeckCounts(newCount: newCards.count, learningCount: learningDue.count + learnAhead.count, reviewCount: reviews.count)
    }

    /// 다음에 보여줄 카드: 지금 due인 학습 → 복습 → 새 카드 → 20분 이내 학습 순서.
    public var nextCardId: Int64? {
        learningDue.first ?? reviews.first ?? newCards.first ?? learnAhead.first
    }
}

public enum StudyQueueBuilder {
    public static let learnAheadLimit: TimeInterval = 20 * 60

    /// 덱 하나(`root`, 하위 덱 포함)의 큐를 계산한다.
    /// 하위 덱 C의 카드는 root에서 C까지 경로의 모든 덱에 남은 한도가 1 이상일 때만 나온다.
    public static func build(
        root: Int64,
        hierarchy: DeckHierarchy,
        cards: [QueueCard],
        doneToday: [DoneReview],
        now: Date,
        dayEnd: Date,
        learnAhead: TimeInterval = learnAheadLimit
    ) -> StudyQueue {
        let subtree = hierarchy.subtree(of: root)

        // 덱마다 오늘 한 개수 (하위 덱 기록 포함)
        var doneNew: [Int64: Int] = [:]
        var doneReview: [Int64: Int] = [:]
        for record in doneToday {
            // root 밖(상위·형제) 덱의 기록은 세지 않는다.
            guard let path = hierarchy.path(from: record.deckId, upTo: root) else { continue }
            for deckId in path {
                switch record.stateBefore {
                case .new: doneNew[deckId, default: 0] += 1
                case .review: doneReview[deckId, default: 0] += 1
                default: break
                }
            }
        }

        var remainingNew: [Int64: Int] = [:]
        var remainingReview: [Int64: Int] = [:]
        for deckId in subtree {
            guard let deck = hierarchy.decks[deckId] else { continue }
            remainingNew[deckId] = max(0, deck.newCardsPerDay - doneNew[deckId, default: 0])
            remainingReview[deckId] = max(0, deck.reviewsPerDay - doneReview[deckId, default: 0])
        }

        var learningDue: [QueueCard] = []
        var learnAheadCards: [QueueCard] = []
        var laterLearning: [Date] = []
        var reviewCandidates: [QueueCard] = []
        var newCandidates: [QueueCard] = []

        let learnAheadCutoff = now.addingTimeInterval(learnAhead)
        for card in cards where !card.isSuspended && subtree.contains(card.deckId) {
            switch card.state {
            case .learning, .relearning:
                if card.due <= now {
                    learningDue.append(card)
                } else if card.due <= learnAheadCutoff {
                    learnAheadCards.append(card)
                } else if card.due < dayEnd {
                    laterLearning.append(card.due)
                }
            case .review:
                if card.due < dayEnd { reviewCandidates.append(card) }
            case .new:
                newCandidates.append(card)
            }
        }

        func take(_ candidates: [QueueCard], remaining: inout [Int64: Int]) -> [Int64] {
            var taken: [Int64] = []
            guard (remaining[root] ?? 0) > 0 else { return [] }
            for card in candidates {
                guard let path = hierarchy.path(from: card.deckId, upTo: root) else { continue }
                if path.allSatisfy({ (remaining[$0] ?? 0) >= 1 }) {
                    taken.append(card.id)
                    for deckId in path { remaining[deckId, default: 0] -= 1 }
                    if (remaining[root] ?? 0) <= 0 { break }
                }
            }
            return taken
        }

        reviewCandidates.sort { ($0.due, $0.id) < ($1.due, $1.id) }
        newCandidates.sort { ($0.newPosition, $0.id) < ($1.newPosition, $1.id) }
        learningDue.sort { ($0.due, $0.id) < ($1.due, $1.id) }
        learnAheadCards.sort { ($0.due, $0.id) < ($1.due, $1.id) }

        let reviews = take(reviewCandidates, remaining: &remainingReview)
        let newCards = take(newCandidates, remaining: &remainingNew)

        return StudyQueue(
            learningDue: learningDue.map(\.id),
            reviews: reviews,
            newCards: newCards,
            learnAhead: learnAheadCards.map(\.id),
            laterLearningDues: laterLearning.sorted()
        )
    }

    /// 여러 덱의 큐를 한꺼번에 계산한다(덱 목록용). `build`를 덱마다 부른 것과 결과가 같다.
    /// 카드를 덱별로 한 번만 나눠 두고 덱마다 그 덱(하위 덱 포함) 카드만 넘긴다.
    /// 덱마다 카드 전체를 훑으면 덱 92개 × 카드 3155장이라 구형 iPhone에서 느리다.
    public static func buildAll(
        roots: [Int64],
        hierarchy: DeckHierarchy,
        cards: [QueueCard],
        doneToday: [DoneReview],
        now: Date,
        dayEnd: Date
    ) -> [Int64: StudyQueue] {
        let byDeck = Dictionary(grouping: cards, by: \.deckId)
        var result: [Int64: StudyQueue] = [:]
        for root in roots where result[root] == nil {
            let subtree = hierarchy.subtree(of: root)
            let subset = subtree.count == 1 ? (byDeck[root] ?? []) : subtree.flatMap { byDeck[$0] ?? [] }
            result[root] = build(root: root, hierarchy: hierarchy, cards: subset, doneToday: doneToday, now: now, dayEnd: dayEnd)
        }
        return result
    }
}

/// 알림용: 앞으로 며칠 동안 날마다 볼 카드 수.
public struct DayForecast: Sendable, Equatable {
    public var dayStart: Date
    /// 그날이 끝날 때까지 due인 복습 카드 수 (밀린 카드 포함, 한도 반영)
    public var reviewCount: Int
    /// 그날 새로 볼 수 있는 새 카드 수 (한도 반영)
    public var newCount: Int

    public var total: Int { reviewCount + newCount }
}

public enum StudyForecast {
    /// 최상위 덱들의 덱별 한도를 반영해 날마다 복습/새 카드 수를 합친다.
    /// 오늘 한 개수는 오늘(offset 0)에만 반영한다.
    public static func forecast(
        hierarchy: DeckHierarchy,
        cards: [QueueCard],
        doneToday: [DoneReview],
        now: Date,
        studyDay: StudyDay,
        days: Int = 7
    ) -> [DayForecast] {
        (0..<days).map { offset in
            let dayStart = studyDay.start(ofDay: offset, from: now)
            let dayEnd = studyDay.start(ofDay: offset + 1, from: now)
            var reviews = 0
            var news = 0
            for root in hierarchy.rootIds {
                let queue = StudyQueueBuilder.build(
                    root: root,
                    hierarchy: hierarchy,
                    cards: cards,
                    doneToday: offset == 0 ? doneToday : [],
                    now: offset == 0 ? now : dayStart,
                    dayEnd: dayEnd
                )
                reviews += queue.reviews.count
                news += queue.newCards.count
            }
            return DayForecast(dayStart: dayStart, reviewCount: reviews, newCount: news)
        }
    }

    /// 지금 볼 수 있는 카드 수 (아이콘 배지).
    public static func dueNowCount(hierarchy: DeckHierarchy, cards: [QueueCard], doneToday: [DoneReview], now: Date, studyDay: StudyDay) -> Int {
        hierarchy.rootIds.reduce(0) { sum, root in
            sum + StudyQueueBuilder.build(
                root: root, hierarchy: hierarchy, cards: cards, doneToday: doneToday,
                now: now, dayEnd: studyDay.end(of: now)
            ).counts.total
        }
    }
}

/// 버튼에 표시할 다음 간격.
public enum IntervalFormatter {
    /// 1시간 미만 "N분", 1일 미만 "N시간", 30일 미만 "N일", 1년 미만 "N.N개월", 그 이상 "N.N년".
    public static func string(seconds: TimeInterval) -> String {
        let minutes = Int((seconds / 60).rounded())
        if minutes < 60 { return "\(max(1, minutes))분" }
        let hours = Int((seconds / 3600).rounded())
        if hours < 24 { return "\(hours)시간" }
        let days = Int((seconds / 86_400).rounded())
        if days < 30 { return "\(days)일" }
        if days < 365 { return String(format: "%.1f개월", Double(days) / 30) }
        return String(format: "%.1f년", Double(days) / 365)
    }
}

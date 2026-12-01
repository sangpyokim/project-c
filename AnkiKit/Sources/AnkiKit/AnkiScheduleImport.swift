import Foundation
import FSRS

/// 앱에서 쓰는 FSRS 인스턴스를 만든다.
public enum SchedulerFactory {
    public static let learningSteps = ["1m", "10m"]
    public static let relearningSteps = ["10m"]

    public static func makeFSRS(desiredRetention: Double = 0.9, maximumInterval: Double = 36500, enableFuzz: Bool = true) -> FSRS {
        FSRS(parameters: FSRSParameters(
            requestRetention: desiredRetention,
            maximumInterval: maximumInterval,
            w: FSRSDefaults.defaultWv6,
            enableFuzz: enableFuzz,
            enableShortTerm: true,
            learningSteps: learningSteps,
            relearningSteps: relearningSteps
        ))
    }
}

/// Anki 카드 한 장을 앱의 학습 상태로 옮긴 결과.
public struct ImportedCardSchedule: Sendable, Equatable {
    public var deckId: Int64
    public var state: CardState
    /// learning/relearning/review 카드의 due. 새 카드는 가져온 시각.
    public var due: Date
    /// 새 카드 순서 번호 (Anki의 new card position). 새 카드가 아니면 0.
    public var newPosition: Int
    public var isSuspended: Bool
    public var scheduledDays: Double
    public var stability: Double
    public var difficulty: Double
    public var reps: Int
    public var lapses: Int
    public var lastReview: Date?

    public init(
        deckId: Int64, state: CardState, due: Date, newPosition: Int, isSuspended: Bool, scheduledDays: Double,
        stability: Double, difficulty: Double, reps: Int, lapses: Int, lastReview: Date?
    ) {
        self.deckId = deckId
        self.state = state
        self.due = due
        self.newPosition = newPosition
        self.isSuspended = isSuspended
        self.scheduledDays = scheduledDays
        self.stability = stability
        self.difficulty = difficulty
        self.reps = reps
        self.lapses = lapses
        self.lastReview = lastReview
    }

    /// FSRS `Card`로 변환.
    public var fsrsCard: Card {
        Card(
            due: due,
            stability: stability,
            difficulty: difficulty,
            elapsedDays: 0,
            scheduledDays: scheduledDays,
            learningSteps: 0,
            reps: reps,
            lapses: lapses,
            state: state,
            lastReview: lastReview
        )
    }
}

/// 가져온 revlog 한 줄 (ReviewRecord로 저장된다).
public struct ImportedReview: Sendable, Equatable {
    public var revlogId: Int64
    public var cardId: Int64
    public var reviewedAt: Date
    /// 0(수동) ~ 4
    public var rating: Int
    public var stateBefore: CardState
    public var stability: Double
    public var difficulty: Double
}

public enum AnkiScheduleConverter {
    /// due 값이 이보다 크면 unix 초 단위 시각(당일 학습 카드)이다.
    public static let timestampThreshold: Int64 = 1_000_000_000

    /// cards.type → FSRS 상태
    public static func state(forAnkiType type: Int) -> CardState {
        switch type {
        case 1: return .learning
        case 2: return .review
        case 3: return .relearning
        default: return .new
        }
    }

    /// 필터 덱(odid != 0)에 들어가 있으면 원래 덱/원래 due를 쓴다.
    public static func homeDeckAndDue(of card: AnkiCard) -> (deckId: Int64, due: Int64) {
        if card.originalDeckId != 0 {
            return (card.originalDeckId, card.originalDue)
        }
        return (card.deckId, card.due)
    }

    /// due 해석. 새 카드면 순서 번호, 1e9보다 크면 unix 초, 그 외는 crt 기준 날짜 번호.
    public static func interpretDue(type: Int, due: Int64, creationTime: Int64, importDate: Date) -> (date: Date, newPosition: Int) {
        if type == 0 {
            return (importDate, Int(clamping: due))
        }
        if due > timestampThreshold {
            return (Date(timeIntervalSince1970: TimeInterval(due)), 0)
        }
        return (Date(timeIntervalSince1970: TimeInterval(creationTime + due * 86_400)), 0)
    }

    /// revlog 재생 결과.
    public struct ReplayResult: Sendable, Equatable {
        /// 마지막 초기화 이후 ease 1~4 기록이 하나라도 있었는지
        public var hasGradedReviews: Bool
        public var card: Card
        public var reviews: [ImportedReview]
    }

    /// 카드의 revlog를 id 순서로 돌면서 FSRS 기억 상태를 재구성한다.
    /// - ease 1~4: `fsrs.next`에 넣는다. now는 revlog id / 1000 시각.
    /// - ease 0 이고 ivl 0: 카드 초기화(Forget)로 보고 리셋한다.
    public static func replay(revlog: [AnkiRevlog], cardId: Int64, fsrs: FSRS) -> ReplayResult {
        let sorted = revlog.sorted { $0.id < $1.id }
        var card = Card(due: sorted.first?.reviewedAt ?? Date(timeIntervalSince1970: 0))
        var graded = false
        var reviews: [ImportedReview] = []

        for entry in sorted {
            let time = entry.reviewedAt
            let before = card.state
            if (1...4).contains(entry.ease), let rating = Rating(rawValue: entry.ease) {
                if let item = try? fsrs.next(card: card, now: time, grade: rating) {
                    card = item.card
                    graded = true
                }
            } else if entry.ease == 0 && entry.interval == 0 {
                card = Card(due: time)
                graded = false
            }
            reviews.append(ImportedReview(
                revlogId: entry.id,
                cardId: cardId,
                reviewedAt: time,
                rating: entry.ease,
                stateBefore: before,
                stability: card.stability,
                difficulty: card.difficulty
            ))
        }
        return ReplayResult(hasGradedReviews: graded, card: card, reviews: reviews)
    }

    /// cards.data의 FSRS 기억 상태 {"s": …, "d": …}
    public static func memoryState(fromCardData data: String) -> (stability: Double, difficulty: Double)? {
        guard !data.isEmpty,
              let object = try? JSONSerialization.jsonObject(with: Data(data.utf8)) as? [String: Any],
              let s = (object["s"] as? NSNumber)?.doubleValue,
              let d = (object["d"] as? NSNumber)?.doubleValue,
              s > 0, d > 0
        else { return nil }
        return (s, d)
    }

    /// Anki 카드 한 장 + 그 카드의 revlog → 앱 학습 상태와 가져올 복습 기록.
    /// state와 due는 Anki cards 행을 그대로 쓰고, 기억 상태(S/D/reps/lapses/lastReview)만 재구성 결과에서 가져온다.
    public static func convert(
        card: AnkiCard,
        revlog: [AnkiRevlog],
        creationTime: Int64,
        importDate: Date,
        fsrs: FSRS
    ) -> (schedule: ImportedCardSchedule, reviews: [ImportedReview]) {
        let (deckId, rawDue) = homeDeckAndDue(of: card)
        let state = state(forAnkiType: card.type)
        let (dueDate, newPosition) = interpretDue(type: card.type, due: rawDue, creationTime: creationTime, importDate: importDate)

        var schedule = ImportedCardSchedule(
            deckId: deckId,
            state: state,
            due: dueDate,
            newPosition: newPosition,
            isSuspended: card.queue == -1,
            scheduledDays: state == .review ? Double(max(card.interval, 0)) : 0,
            stability: 0,
            difficulty: 0,
            reps: 0,
            lapses: 0,
            lastReview: nil
        )

        let replayed = replay(revlog: revlog, cardId: card.id, fsrs: fsrs)

        if state == .new {
            // 새 카드는 기억 상태가 없다.
            return (schedule, replayed.reviews)
        }

        if replayed.hasGradedReviews {
            schedule.stability = replayed.card.stability
            schedule.difficulty = replayed.card.difficulty
            schedule.reps = replayed.card.reps
            schedule.lapses = replayed.card.lapses
            schedule.lastReview = replayed.card.lastReview
            return (schedule, replayed.reviews)
        }

        // revlog가 없으면 cards.data → 그것도 없으면 근사값.
        schedule.reps = card.reps
        schedule.lapses = card.lapses
        if let memory = memoryState(fromCardData: card.data) {
            schedule.stability = memory.stability
            schedule.difficulty = memory.difficulty
        } else if state == .review || state == .relearning {
            schedule.stability = max(Double(card.interval), 0.1)
            schedule.difficulty = 5
        }
        if state == .review, card.interval > 0 {
            // 마지막 복습일 ≈ due - ivl
            let estimated = dueDate.addingTimeInterval(-Double(card.interval) * 86_400)
            schedule.lastReview = min(estimated, importDate)
        }
        return (schedule, replayed.reviews)
    }
}

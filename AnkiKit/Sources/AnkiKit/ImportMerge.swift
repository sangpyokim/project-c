import Foundation

/// 앱에 이미 저장된 데이터의 ID 목록. 재가져오기 때 한 번에 읽어서 넘긴다.
public struct ExistingImportIDs: Sendable, Equatable {
    public var notetypes: Set<Int64>
    public var decks: Set<Int64>
    public var notes: Set<Int64>
    public var cards: Set<Int64>
    public var reviews: Set<Int64>

    public init(notetypes: Set<Int64> = [], decks: Set<Int64> = [], notes: Set<Int64> = [], cards: Set<Int64> = [], reviews: Set<Int64> = []) {
        self.notetypes = notetypes
        self.decks = decks
        self.notes = notes
        self.cards = cards
        self.reviews = reviews
    }
}

/// 같은 덱을 다시 가져올 때의 처리 계획.
/// - 노트 내용과 노트타입: 갱신
/// - 덱: 이름만 갱신하고 사용자가 바꾼 덱별 한도는 유지
/// - 이미 있는 카드: 학습 상태 유지 (덱 이동만 반영)
/// - 새 카드: 추가
/// - revlog: 아직 없는 id만 추가
public struct ImportPlan: Sendable, Equatable {
    public var notetypesToInsert: [Int64] = []
    public var notetypesToUpdate: [Int64] = []
    public var decksToInsert: [Int64] = []
    public var decksToUpdate: [Int64] = []
    public var notesToInsert: [Int64] = []
    public var notesToUpdate: [Int64] = []
    public var cardsToInsert: [Int64] = []
    public var cardsToKeep: [Int64] = []
    public var reviewsToInsert: [Int64] = []

    public init() {}
}

/// 앱에 저장된 덱 설정 (재가져오기 병합 입력/출력).
public struct StoredDeckSettings: Sendable, Equatable {
    public var id: Int64
    public var name: String
    public var newCardsPerDay: Int?
    public var reviewsPerDay: Int?

    public init(id: Int64, name: String, newCardsPerDay: Int? = nil, reviewsPerDay: Int? = nil) {
        self.id = id
        self.name = name
        self.newCardsPerDay = newCardsPerDay
        self.reviewsPerDay = reviewsPerDay
    }
}

/// 앱에 저장된 카드의 학습 상태 (재가져오기 병합 입력/출력).
public struct StoredCardState: Sendable, Equatable {
    public var id: Int64
    public var schedule: ImportedCardSchedule

    public init(id: Int64, schedule: ImportedCardSchedule) {
        self.id = id
        self.schedule = schedule
    }
}

public enum ImportMerge {
    public static func plan(
        notetypeIds: [Int64],
        deckIds: [Int64],
        noteIds: [Int64],
        cardIds: [Int64],
        revlogIds: [Int64],
        existing: ExistingImportIDs
    ) -> ImportPlan {
        var plan = ImportPlan()
        for id in notetypeIds {
            if existing.notetypes.contains(id) { plan.notetypesToUpdate.append(id) } else { plan.notetypesToInsert.append(id) }
        }
        for id in deckIds {
            if existing.decks.contains(id) { plan.decksToUpdate.append(id) } else { plan.decksToInsert.append(id) }
        }
        for id in noteIds {
            if existing.notes.contains(id) { plan.notesToUpdate.append(id) } else { plan.notesToInsert.append(id) }
        }
        for id in cardIds {
            if existing.cards.contains(id) { plan.cardsToKeep.append(id) } else { plan.cardsToInsert.append(id) }
        }
        var seen = existing.reviews
        for id in revlogIds where !seen.contains(id) {
            plan.reviewsToInsert.append(id)
            seen.insert(id)
        }
        return plan
    }

    /// 컬렉션 전체로 계획을 세운다. 덱은 목록에 보이는 덱만 대상이다.
    public static func plan(for collection: AnkiCollection, existing: ExistingImportIDs) -> ImportPlan {
        plan(
            notetypeIds: collection.notetypes.map(\.id),
            deckIds: collection.visibleDecks.map(\.id),
            noteIds: collection.notes.map(\.id),
            cardIds: collection.cards.map(\.id),
            revlogIds: collection.revlog.map(\.id),
            existing: existing
        )
    }

    /// 덱 병합: 이름은 새 값, 하루 한도는 기존 값.
    public static func mergeDeck(existing: StoredDeckSettings?, incoming: AnkiDeck) -> StoredDeckSettings {
        guard let existing else {
            return StoredDeckSettings(id: incoming.id, name: incoming.name)
        }
        var merged = existing
        merged.name = incoming.name
        return merged
    }

    /// 카드 병합: 이미 있으면 학습 상태를 그대로 두고 덱만 맞춘다. 없으면 가져온 상태를 쓴다.
    public static func mergeCard(existing: StoredCardState?, incoming: StoredCardState) -> StoredCardState {
        guard var merged = existing else { return incoming }
        merged.schedule.deckId = incoming.schedule.deckId
        return merged
    }
}

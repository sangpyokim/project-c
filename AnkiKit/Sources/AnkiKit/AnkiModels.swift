import Foundation

/// apkg 안에서 실제로 읽은 컬렉션 파일 종류.
public enum CollectionFileKind: String, Sendable, Equatable {
    /// `collection.anki21b` (zstd 압축, schema 18)
    case anki21b = "collection.anki21b"
    /// `collection.anki21` (schema 11)
    case anki21 = "collection.anki21"
    /// `collection.anki2` (schema 11, 가장 오래된 형식)
    case anki2 = "collection.anki2"
}

public struct AnkiTemplate: Sendable, Equatable, Codable, Hashable {
    public var ord: Int
    public var name: String
    public var qfmt: String
    public var afmt: String

    public init(ord: Int, name: String, qfmt: String, afmt: String) {
        self.ord = ord
        self.name = name
        self.qfmt = qfmt
        self.afmt = afmt
    }
}

public struct AnkiNotetype: Sendable, Equatable, Codable, Hashable {
    public enum Kind: Int, Sendable, Codable {
        case normal = 0
        case cloze = 1
    }

    public var id: Int64
    public var name: String
    public var kind: Kind
    public var css: String
    /// ord 순서로 정렬된 필드 이름
    public var fields: [String]
    /// ord 순서로 정렬된 템플릿
    public var templates: [AnkiTemplate]

    public init(id: Int64, name: String, kind: Kind, css: String, fields: [String], templates: [AnkiTemplate]) {
        self.id = id
        self.name = name
        self.kind = kind
        self.css = css
        self.fields = fields
        self.templates = templates
    }
}

public struct AnkiDeck: Sendable, Equatable, Hashable {
    public var id: Int64
    /// 계층은 `부모::자식` 형태로 통일한다.
    public var name: String

    public init(id: Int64, name: String) {
        self.id = id
        self.name = name
    }
}

public struct AnkiNote: Sendable, Equatable {
    public var id: Int64
    public var notetypeId: Int64
    public var fields: [String]
    public var tags: [String]

    public init(id: Int64, notetypeId: Int64, fields: [String], tags: [String]) {
        self.id = id
        self.notetypeId = notetypeId
        self.fields = fields
        self.tags = tags
    }
}

/// `cards` 테이블의 한 행 (필요한 열만).
public struct AnkiCard: Sendable, Equatable {
    public var id: Int64
    public var noteId: Int64
    public var deckId: Int64
    public var ord: Int
    public var type: Int
    public var queue: Int
    public var due: Int64
    public var interval: Int
    public var factor: Int
    public var reps: Int
    public var lapses: Int
    public var originalDue: Int64
    public var originalDeckId: Int64
    public var data: String

    public init(
        id: Int64, noteId: Int64, deckId: Int64, ord: Int = 0, type: Int = 0, queue: Int = 0, due: Int64 = 0,
        interval: Int = 0, factor: Int = 0, reps: Int = 0, lapses: Int = 0,
        originalDue: Int64 = 0, originalDeckId: Int64 = 0, data: String = ""
    ) {
        self.id = id
        self.noteId = noteId
        self.deckId = deckId
        self.ord = ord
        self.type = type
        self.queue = queue
        self.due = due
        self.interval = interval
        self.factor = factor
        self.reps = reps
        self.lapses = lapses
        self.originalDue = originalDue
        self.originalDeckId = originalDeckId
        self.data = data
    }
}

/// `revlog` 테이블의 한 행.
public struct AnkiRevlog: Sendable, Equatable {
    /// 복습 시각(ms 타임스탬프)
    public var id: Int64
    public var cardId: Int64
    /// 0(수동) ~ 4
    public var ease: Int
    public var interval: Int
    public var lastInterval: Int
    public var factor: Int
    public var time: Int
    public var type: Int

    public init(id: Int64, cardId: Int64, ease: Int, interval: Int = 0, lastInterval: Int = 0, factor: Int = 0, time: Int = 0, type: Int = 0) {
        self.id = id
        self.cardId = cardId
        self.ease = ease
        self.interval = interval
        self.lastInterval = lastInterval
        self.factor = factor
        self.time = time
        self.type = type
    }

    public var reviewedAt: Date { Date(timeIntervalSince1970: TimeInterval(id) / 1000) }
}

public struct AnkiCollection: Sendable {
    public var fileKind: CollectionFileKind
    public var schemaVersion: Int
    /// col.crt (unix 초). 날짜 번호 due의 기준이다.
    public var creationTime: Int64
    public var notetypes: [AnkiNotetype]
    /// 필터 덱을 뺀 모든 덱 (빈 덱 포함)
    public var decks: [AnkiDeck]
    public var notes: [AnkiNote]
    public var cards: [AnkiCard]
    public var revlog: [AnkiRevlog]

    public init(
        fileKind: CollectionFileKind, schemaVersion: Int, creationTime: Int64,
        notetypes: [AnkiNotetype], decks: [AnkiDeck], notes: [AnkiNote], cards: [AnkiCard], revlog: [AnkiRevlog]
    ) {
        self.fileKind = fileKind
        self.schemaVersion = schemaVersion
        self.creationTime = creationTime
        self.notetypes = notetypes
        self.decks = decks
        self.notes = notes
        self.cards = cards
        self.revlog = revlog
    }

    /// 카드가 실제로 속한 덱 ID (필터 덱에 있으면 원래 덱).
    public func homeDeckId(of card: AnkiCard) -> Int64 {
        card.originalDeckId != 0 ? card.originalDeckId : card.deckId
    }

    /// 목록에 보여줄 덱: 자기나 하위 덱에 카드가 하나라도 있는 덱.
    /// (카드도 없고 하위 덱도 없는 빈 `Default` 같은 덱은 빠진다.)
    public var visibleDecks: [AnkiDeck] {
        let deckIdsWithCards = Set(cards.map(homeDeckId(of:)))
        let namesWithCards = decks.filter { deckIdsWithCards.contains($0.id) }.map(\.name)
        return decks.filter { deck in
            namesWithCards.contains { $0 == deck.name || $0.hasPrefix(deck.name + "::") }
        }
    }
}

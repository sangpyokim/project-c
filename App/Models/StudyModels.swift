import Foundation
import SwiftData
import AnkiKit
import FSRS

// SwiftData 모델끼리는 relationship 대신 Int64 ID로 연결한다.
// FSRS 모듈의 Card / ReviewLog와 이름이 겹치지 않게 Study*, ReviewRecord로 짓는다.

@Model
final class StudyDeck {
    @Attribute(.unique) var id: Int64
    /// `부모::자식`
    var name: String
    /// nil이면 설정의 기본값
    var newCardsPerDay: Int?
    var reviewsPerDay: Int?
    var isExpanded: Bool

    init(id: Int64, name: String, newCardsPerDay: Int? = nil, reviewsPerDay: Int? = nil, isExpanded: Bool = false) {
        self.id = id
        self.name = name
        self.newCardsPerDay = newCardsPerDay
        self.reviewsPerDay = reviewsPerDay
        self.isExpanded = isExpanded
    }

    var shortName: String { name.components(separatedBy: "::").last ?? name }
    var depth: Int { name.components(separatedBy: "::").count - 1 }
}

@Model
final class StudyNotetype {
    @Attribute(.unique) var id: Int64
    var name: String
    var kindRaw: Int
    var css: String
    var fieldNames: [String]
    /// [AnkiTemplate] JSON
    var templatesData: Data

    init(_ notetype: AnkiNotetype) {
        id = notetype.id
        name = notetype.name
        kindRaw = notetype.kind.rawValue
        css = notetype.css
        fieldNames = notetype.fields
        templatesData = (try? JSONEncoder().encode(notetype.templates)) ?? Data()
    }

    func update(from notetype: AnkiNotetype) {
        name = notetype.name
        kindRaw = notetype.kind.rawValue
        css = notetype.css
        fieldNames = notetype.fields
        templatesData = (try? JSONEncoder().encode(notetype.templates)) ?? Data()
    }

    var ankiNotetype: AnkiNotetype {
        AnkiNotetype(
            id: id,
            name: name,
            kind: AnkiNotetype.Kind(rawValue: kindRaw) ?? .normal,
            css: css,
            fields: fieldNames,
            templates: (try? JSONDecoder().decode([AnkiTemplate].self, from: templatesData)) ?? []
        )
    }
}

@Model
final class StudyNote {
    @Attribute(.unique) var id: Int64
    var notetypeId: Int64
    var fields: [String]
    var tags: [String]

    init(_ note: AnkiNote) {
        id = note.id
        notetypeId = note.notetypeId
        fields = note.fields
        tags = note.tags
    }

    func update(from note: AnkiNote) {
        notetypeId = note.notetypeId
        fields = note.fields
        tags = note.tags
    }
}

@Model
final class StudyCard {
    @Attribute(.unique) var id: Int64
    var noteId: Int64
    var deckId: Int64
    var ord: Int
    var stateRaw: Int
    var due: Date
    /// Anki의 새 카드 순서 번호
    var newPosition: Int
    var isSuspended: Bool
    var stability: Double
    var difficulty: Double
    var elapsedDays: Double
    var scheduledDays: Double
    var learningSteps: Int
    var reps: Int
    var lapses: Int
    var lastReview: Date?

    init(id: Int64, noteId: Int64, ord: Int, schedule: ImportedCardSchedule) {
        self.id = id
        self.noteId = noteId
        self.ord = ord
        deckId = schedule.deckId
        stateRaw = schedule.state.rawValue
        due = schedule.due
        newPosition = schedule.newPosition
        isSuspended = schedule.isSuspended
        stability = schedule.stability
        difficulty = schedule.difficulty
        elapsedDays = 0
        scheduledDays = schedule.scheduledDays
        learningSteps = 0
        reps = schedule.reps
        lapses = schedule.lapses
        lastReview = schedule.lastReview
    }

    var state: CardState {
        get { CardState(rawValue: stateRaw) ?? .new }
        set { stateRaw = newValue.rawValue }
    }

    var schedule: ImportedCardSchedule {
        ImportedCardSchedule(
            deckId: deckId, state: state, due: due, newPosition: newPosition, isSuspended: isSuspended,
            scheduledDays: scheduledDays, stability: stability, difficulty: difficulty,
            reps: reps, lapses: lapses, lastReview: lastReview
        )
    }

    /// FSRS 계산용 카드
    var fsrsCard: Card {
        Card(
            due: due, stability: stability, difficulty: difficulty, elapsedDays: elapsedDays,
            scheduledDays: scheduledDays, learningSteps: learningSteps, reps: reps, lapses: lapses,
            state: state, lastReview: lastReview
        )
    }

    /// FSRS 결과를 반영한다. 새 카드 순서/일시정지/덱은 그대로.
    func apply(_ card: Card) {
        due = card.due
        stability = card.stability
        difficulty = card.difficulty
        elapsedDays = card.elapsedDays
        scheduledDays = card.scheduledDays
        learningSteps = card.learningSteps
        reps = card.reps
        lapses = card.lapses
        state = card.state
        lastReview = card.lastReview
    }

    var queueCard: QueueCard {
        QueueCard(id: id, deckId: deckId, state: state, due: due, newPosition: newPosition, isSuspended: isSuspended)
    }
}

@Model
final class ReviewRecord {
    /// 가져온 기록은 Anki revlog id, 앱에서 한 기록은 ms 타임스탬프
    @Attribute(.unique) var id: Int64
    var cardId: Int64
    var deckId: Int64
    var reviewedAt: Date
    /// 0(수동) ~ 4
    var rating: Int
    var stateBeforeRaw: Int
    var stability: Double
    var difficulty: Double
    var isImported: Bool

    init(id: Int64, cardId: Int64, deckId: Int64, reviewedAt: Date, rating: Int, stateBefore: CardState,
         stability: Double, difficulty: Double, isImported: Bool) {
        self.id = id
        self.cardId = cardId
        self.deckId = deckId
        self.reviewedAt = reviewedAt
        self.rating = rating
        self.stateBeforeRaw = stateBefore.rawValue
        self.stability = stability
        self.difficulty = difficulty
        self.isImported = isImported
    }

    var stateBefore: CardState { CardState(rawValue: stateBeforeRaw) ?? .new }
}

enum StudySchema {
    static let models: [any PersistentModel.Type] = [
        StudyDeck.self, StudyNotetype.self, StudyNote.self, StudyCard.self, ReviewRecord.self,
    ]

    static func makeContainer(inMemory: Bool = false) throws -> ModelContainer {
        let configuration = ModelConfiguration(isStoredInMemoryOnly: inMemory)
        return try ModelContainer(for: Schema(models), configurations: configuration)
    }
}

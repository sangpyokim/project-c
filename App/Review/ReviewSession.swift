import Foundation
import SwiftData
import Observation
import AnkiKit
import FSRS
import os

/// 덱 하나(하위 덱 포함)의 복습 세션.
@MainActor
@Observable
final class ReviewSession {
    enum Phase: Equatable {
        case loading
        case question
        case answer
        /// 남은 카드가 나중에 볼 학습 카드뿐: 그 시각까지 대기
        case waiting(until: Date)
        case finished
        case failed(String)
    }

    struct ButtonPreview: Identifiable, Equatable {
        let rating: Rating
        let intervalText: String
        var id: Int { rating.rawValue }
    }

    let deckId: Int64
    private(set) var deckName = ""
    private(set) var phase: Phase = .loading
    private(set) var counts = DeckCounts()
    /// 지금 카드가 어느 줄(새/학습/복습)에 속하는지
    private(set) var currentKind: CardState?
    private(set) var rendered: RenderedCard?
    private(set) var previews: [ButtonPreview] = []
    private(set) var reviewedCount = 0
    private(set) var canUndo = false
    /// 웹뷰를 다시 로드하게 하는 값
    private(set) var pageID = UUID().uuidString
    private(set) var html = ""

    private let context: ModelContext
    private let settings: AppSettings
    private let fsrs: FSRS
    private let studyDay = StudyDay.app
    private var currentCard: StudyCard?
    private var previewResult: IPreview?
    private var previewTime = Date()
    private var notetypeCache: [Int64: AnkiNotetype] = [:]
    private var deckNames: [Int64: String] = [:]
    private var undoStack: [UndoEntry] = []
    private var lastRecordId: Int64 = 0
    private var nightMode = false
    private let logger = Logger(subsystem: "com.mark.projectc.flashcards", category: "review")

    private struct UndoEntry {
        let cardId: Int64
        let recordId: Int64
        let before: ImportedCardSchedule
        let elapsedDays: Double
        let learningSteps: Int
    }

    init(deckId: Int64, context: ModelContext, settings: AppSettings = .current) {
        self.deckId = deckId
        self.context = context
        self.settings = settings
        // 설정이 바뀌면 세션마다 새 FSRS 인스턴스를 만든다. 이미 잡힌 due는 바꾸지 않는다.
        self.fsrs = settings.makeFSRS()
    }

    var currentCardId: Int64? { currentCard?.id }

    var currentSounds: [String] {
        guard let rendered else { return [] }
        return phase == .answer ? rendered.answerSounds : rendered.questionSounds
    }

    /// 화면이 뜰 때 자동 재생할 소리
    var autoplaySounds: [String] {
        guard let rendered else { return [] }
        switch phase {
        case .question: return rendered.questionSounds
        case .answer: return rendered.answerAutoplaySounds
        default: return []
        }
    }

    func setNightMode(_ on: Bool) {
        guard on != nightMode else { return }
        nightMode = on
        if phase == .question || phase == .answer { rebuildHTML() }
    }

    // MARK: 다음 카드

    func loadNext() {
        do {
            let decks = try context.fetch(FetchDescriptor<StudyDeck>())
            deckNames = Dictionary(decks.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
            deckName = deckNames[deckId]?.components(separatedBy: "::").last ?? ""

            let snapshot = try StudySnapshot.load(context: context, settings: settings)
            let queue = snapshot.queue(for: deckId)
            counts = queue.counts

            guard let nextId = queue.nextCardId else {
                currentCard = nil
                rendered = nil
                currentKind = nil
                if let later = queue.laterLearningDue {
                    phase = .waiting(until: later.addingTimeInterval(-StudyQueueBuilder.learnAheadLimit))
                } else {
                    phase = .finished
                }
                return
            }

            let descriptor = FetchDescriptor<StudyCard>(predicate: #Predicate { $0.id == nextId })
            guard let card = try context.fetch(descriptor).first else {
                phase = .failed("카드를 찾을 수 없습니다.")
                return
            }
            currentCard = card
            currentKind = card.state == .relearning ? .learning : card.state
            rendered = try render(card)
            previews = []
            previewResult = nil
            phase = .question
            rebuildHTML()
        } catch {
            phase = .failed("카드를 불러오지 못했습니다: \(error.localizedDescription)")
        }
    }

    private func render(_ card: StudyCard) throws -> RenderedCard {
        let noteId = card.noteId
        guard let note = try context.fetch(FetchDescriptor<StudyNote>(predicate: #Predicate { $0.id == noteId })).first else {
            throw SessionError.missing("노트")
        }
        let notetype: AnkiNotetype
        if let cached = notetypeCache[note.notetypeId] {
            notetype = cached
        } else {
            let notetypeId = note.notetypeId
            guard let stored = try context.fetch(FetchDescriptor<StudyNotetype>(predicate: #Predicate { $0.id == notetypeId })).first else {
                throw SessionError.missing("노트타입")
            }
            notetype = stored.ankiNotetype
            notetypeCache[notetypeId] = notetype
        }
        return CardRenderer.render(CardRenderRequest(
            notetype: notetype,
            fieldValues: note.fields,
            tags: note.tags,
            deckName: deckNames[card.deckId] ?? "",
            cardOrd: card.ord
        ))
    }

    private func rebuildHTML() {
        guard let rendered else { return }
        let side: CardSide = phase == .answer ? .answer : .question
        html = CardRenderer.htmlDocument(
            body: side == .answer ? rendered.answer : rendered.question,
            css: rendered.css,
            cardOrd: rendered.cardOrd,
            nightMode: nightMode,
            side: side
        )
        pageID = UUID().uuidString
    }

    // MARK: 정답 보기 / 답하기

    func showAnswer() {
        guard phase == .question, let card = currentCard else { return }
        let now = Date()
        do {
            let preview = try fsrs.repeat(card: card.fsrsCard, now: now)
            previewResult = preview
            previewTime = now
            previews = [Rating.again, .hard, .good, .easy].map { rating in
                let due = preview[rating]?.card.due ?? now
                return ButtonPreview(rating: rating, intervalText: IntervalFormatter.string(seconds: due.timeIntervalSince(now)))
            }
        } catch {
            previews = []
            logger.error("FSRS 미리보기 실패: \(error.localizedDescription, privacy: .public)")
        }
        phase = .answer
        rebuildHTML()
    }

    func answer(_ rating: Rating) {
        guard phase == .answer, let card = currentCard else { return }
        do {
            // 미리보기와 같은 시각의 결과를 써서, 버튼에 보인 간격이 그대로 적용되게 한다.
            let item: RecordLogItem
            if let previewed = previewResult?[rating] {
                item = previewed
            } else {
                item = try fsrs.next(card: card.fsrsCard, now: Date(), grade: rating)
            }

            let before = card.schedule
            let entry = UndoEntry(
                cardId: card.id, recordId: nextRecordId(), before: before,
                elapsedDays: card.elapsedDays, learningSteps: card.learningSteps
            )
            card.apply(item.card)
            context.insert(ReviewRecord(
                id: entry.recordId,
                cardId: card.id,
                deckId: card.deckId,
                reviewedAt: Date(),
                rating: rating.rawValue,
                stateBefore: before.state,
                stability: item.card.stability,
                difficulty: item.card.difficulty,
                isImported: false
            ))
            try context.save()
            undoStack.append(entry)
            canUndo = true
            reviewedCount += 1
            logger.notice("ANSWER card=\(card.id) rating=\(rating.rawValue) before=\(before.state.rawValue) due=\(item.card.due.timeIntervalSince1970)")
        } catch {
            phase = .failed("답을 저장하지 못했습니다: \(error.localizedDescription)")
            return
        }
        loadNext()
    }

    /// 마지막 답변 되돌리기: 답하기 전 상태로 복원하고 ReviewRecord를 지운다.
    func undo() {
        guard let entry = undoStack.popLast() else { return }
        canUndo = !undoStack.isEmpty
        do {
            let cardId = entry.cardId
            let recordId = entry.recordId
            if let card = try context.fetch(FetchDescriptor<StudyCard>(predicate: #Predicate { $0.id == cardId })).first {
                let s = entry.before
                card.deckId = s.deckId
                card.state = s.state
                card.due = s.due
                card.newPosition = s.newPosition
                card.isSuspended = s.isSuspended
                card.scheduledDays = s.scheduledDays
                card.stability = s.stability
                card.difficulty = s.difficulty
                card.reps = s.reps
                card.lapses = s.lapses
                card.lastReview = s.lastReview
                card.elapsedDays = entry.elapsedDays
                card.learningSteps = entry.learningSteps
            }
            try context.delete(model: ReviewRecord.self, where: #Predicate { $0.id == recordId })
            try context.save()
            reviewedCount = max(0, reviewedCount - 1)

            // 되돌린 카드를 다시 보여준다.
            if let card = try context.fetch(FetchDescriptor<StudyCard>(predicate: #Predicate { $0.id == cardId })).first {
                let snapshot = try StudySnapshot.load(context: context, settings: settings)
                counts = snapshot.queue(for: deckId).counts
                currentCard = card
                currentKind = card.state == .relearning ? .learning : card.state
                rendered = try render(card)
                previews = []
                previewResult = nil
                phase = .question
                rebuildHTML()
            } else {
                loadNext()
            }
        } catch {
            phase = .failed("되돌리지 못했습니다: \(error.localizedDescription)")
        }
    }

    private func nextRecordId() -> Int64 {
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        lastRecordId = max(now, lastRecordId + 1)
        return lastRecordId
    }

    enum SessionError: LocalizedError {
        case missing(String)
        var errorDescription: String? {
            switch self {
            case .missing(let what): return "\(what) 데이터를 찾을 수 없습니다."
            }
        }
    }
}

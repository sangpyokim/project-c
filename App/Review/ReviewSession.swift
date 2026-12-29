import Foundation
import SwiftData
import Observation
import AnkiKit
import FSRS
import os

/// 덱 하나(하위 덱 포함)의 복습 세션.
///
/// 카드를 넘길 때 할 일을 최소로 줄인다.
/// - 큐는 메모리의 스냅샷(`StudySnapshot` + `QueueCardCache`)으로 계산하고, 답한 카드만 고친다.
/// - 다음에 볼 카드는 지금 카드가 화면에 뜬 뒤에 미리 렌더링해 둔다(`cardDidAppear`).
/// - 저장, 정답 버튼 간격 계산도 카드가 화면에 뜬 뒤로 미룬다.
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

    private let sessionStart = Date()
    let deckId: Int64
    private(set) var deckName = ""
    private(set) var phase: Phase = .loading
    private(set) var counts = DeckCounts()
    /// 이 덱(하위 덱 포함)의 오늘 공부 요약. 대기·완료 화면에 보여준다.
    private(set) var summary: StudySummary?
    /// 지금 카드가 어느 줄(새/학습/복습)에 속하는지
    private(set) var currentKind: CardState?
    private(set) var rendered: RenderedCard?
    private(set) var previews: [ButtonPreview] = []
    private(set) var reviewedCount = 0
    private(set) var canUndo = false
    /// 웹뷰에 보여줄 내용. `pageID`는 보여줄 때마다 바뀐다.
    private(set) var page = CardPage(body: "", css: "", bodyClass: "card", scrollToAnswer: false)
    private(set) var pageID = 0

    @ObservationIgnored private let context: ModelContext
    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private let fsrs: FSRS
    @ObservationIgnored private let studyDay = StudyDay.app
    @ObservationIgnored private var snapshot: StudySnapshot?
    @ObservationIgnored private var currentCard: StudyCard?
    @ObservationIgnored private var pronunciation: (word: String, originalSound: String)?
    /// 지금 카드 다음에 나올 것 같은 카드 (지금 카드가 화면에 뜬 뒤 미리 렌더링한다)
    @ObservationIgnored private var upcomingId: Int64?
    @ObservationIgnored private var prefetched: PreparedCard?
    /// 앞면이 뜬 뒤 미리 계산한 정답 버튼 간격
    @ObservationIgnored private var readyPreviews: (at: Date, items: [ButtonPreview])?
    /// 답한 내용을 아직 디스크에 저장하지 않았음 (다음 카드가 화면에 뜬 뒤 저장한다)
    @ObservationIgnored private var needsSave = false
    @ObservationIgnored private var notetypeCache: [Int64: AnkiNotetype] = [:]
    @ObservationIgnored private var deckNames: [Int64: String] = [:]
    @ObservationIgnored private var undoStack: [UndoEntry] = []
    @ObservationIgnored private var lastRecordId: Int64 = 0
    @ObservationIgnored private var nightMode = false
    @ObservationIgnored private let logger = Logger(subsystem: "com.mark.projectc.flashcards", category: "review")

    private struct UndoEntry {
        let cardId: Int64
        let recordId: Int64
        let before: ImportedCardSchedule
        let elapsedDays: Double
        let learningSteps: Int
    }

    private struct PreparedCard {
        let card: StudyCard
        let rendered: RenderedCard
        let pronunciation: (word: String, originalSound: String)?
    }

    init(deckId: Int64, context: ModelContext, settings: AppSettings = .current) {
        self.deckId = deckId
        self.context = context
        self.settings = settings
        // 설정이 바뀌면 세션마다 새 FSRS 인스턴스를 만든다. 이미 잡힌 due는 바꾸지 않는다.
        self.fsrs = settings.makeFSRS()
        // 예문·동의어(약 1MB)는 첫 앞면을 보는 동안 백그라운드에서 읽는다. 정답을 열 때는 이미 읽혀 있다.
        if settings.showNoteExtras { NoteExtraStore.warmUp() }
    }

    var currentCardId: Int64? { currentCard?.id }

    func correctedPronunciation(for sounds: [String]) -> String? {
        guard let pronunciation, sounds == [pronunciation.originalSound] else { return nil }
        return pronunciation.word
    }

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
        if phase == .question || phase == .answer { updatePage() }
    }

    // MARK: 다음 카드

    /// 처음 열 때, 대기가 끝났을 때, 앱에 돌아왔을 때: 덱과 오늘 기록을 다시 읽고 다음 카드를 고른다.
    func loadNext() {
        do {
            try reloadSnapshot(now: Date())
            try showNext()
        } catch {
            phase = .failed("카드를 불러오지 못했습니다: \(error.localizedDescription)")
        }
    }

    private func reloadSnapshot(now: Date) throws {
        if deckNames.isEmpty {
            let decks = try context.fetch(FetchDescriptor<StudyDeck>())
            deckNames = Dictionary(decks.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
            deckName = deckNames[deckId]?.components(separatedBy: "::").last ?? ""
        }
        snapshot = try StudySnapshot.load(context: context, settings: settings, now: now, studyDay: studyDay)
    }

    /// 답한 뒤: DB를 다시 읽지 않고 메모리의 스냅샷에 답한 결과만 반영해서 다음 카드를 고른다.
    private func advance(adding done: DoneReview) throws {
        let now = Date()
        if let current = snapshot, current.dayStart == studyDay.start(of: now) {
            snapshot = current.applying(cards: try QueueCardCache.shared.cards(context: context), adding: done, now: now)
        } else {
            // 새벽 4시가 지났으면 오늘 기록을 다시 읽는다.
            try reloadSnapshot(now: now)
        }
        try showNext()
    }

    private func showNext() throws {
        guard let snapshot else { return }
        let queue = Perf.measure("queue.build") { snapshot.queue(for: deckId, sessionStart: sessionStart) }
        counts = queue.counts

        var forcedId: Int64?
        #if DEBUG
        forcedId = debugForcedCardId()
        #endif
        guard let nextId = forcedId ?? queue.nextCardId else {
            currentCard = nil
            pronunciation = nil
            rendered = nil
            currentKind = nil
            previews = []
            prefetched = nil
            upcomingId = nil
            // 덱 목록 요약과 같은 기준: 가장 빠른 학습 카드가 큐에 다시 나오는 시각
            let summary = snapshot.summary(for: deckId)
            self.summary = summary
            if let next = summary.nextLearning {
                phase = .waiting(until: next.availableAt)
            } else {
                phase = .finished
            }
            flushSave()
            return
        }

        let next: PreparedCard
        if let ready = prefetched, ready.card.id == nextId {
            next = ready
        } else {
            next = try prepare(cardId: nextId)
        }
        prefetched = nil
        // 지금 카드를 답하면 큐에서 빠지므로, 그다음 카드는 큐 순서에서 지금 카드 다음이다.
        let order = queue.learningDue + queue.reviews + queue.newCards
        upcomingId = order.first { $0 != nextId }
        present(next)
    }

    #if DEBUG
    @ObservationIgnored private var didForceDebugNote = false

    /// 디버그 실행 인자 `-forceNote <노트 ID>`: 첫 카드로 그 노트의 카드를 보여준다(화면 확인용).
    private func debugForcedCardId() -> Int64? {
        guard !didForceDebugNote else { return nil }
        didForceDebugNote = true
        guard let noteId = Int64(UserDefaults.standard.string(forKey: "forceNote") ?? "") else { return nil }
        let descriptor = FetchDescriptor<StudyCard>(predicate: #Predicate { $0.noteId == noteId })
        return try? context.fetch(descriptor).first?.id
    }
    #endif

    private func present(_ prepared: PreparedCard) {
        currentCard = prepared.card
        currentKind = prepared.card.state == .relearning ? .learning : prepared.card.state
        rendered = prepared.rendered
        pronunciation = prepared.pronunciation
        previews = []
        readyPreviews = nil
        phase = .question
        updatePage()
    }

    private func prepare(cardId: Int64) throws -> PreparedCard {
        try Perf.measure("card.prepare") {
            let descriptor = FetchDescriptor<StudyCard>(predicate: #Predicate { $0.id == cardId })
            guard let card = try context.fetch(descriptor).first else {
                throw SessionError.missing("카드")
            }
            return try render(card)
        }
    }

    private func render(_ card: StudyCard) throws -> PreparedCard {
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
        var fields = note.fields
        let pronunciation = ETSHeadwordCorrection.apply(to: &fields, noteId: noteId)
        let rendered = CardRenderer.render(CardRenderRequest(
            notetype: notetype,
            fieldValues: fields,
            tags: note.tags,
            deckName: deckNames[card.deckId] ?? "",
            cardOrd: card.ord
        ))
        return PreparedCard(card: card, rendered: rendered, pronunciation: pronunciation)
    }

    private func updatePage() {
        guard let rendered else { return }
        let side: CardSide = phase == .answer ? .answer : .question
        var body = side == .answer ? rendered.answer : rendered.question
        // 앱에 넣어 둔 예문·동의어는 뒷면 아래에 붙인다. 정답을 열 때 찾으므로 공부 화면을 여는 길에는
        // 예문 파일을 읽지 않는다(그때는 백그라운드에서 이미 읽혀 있다).
        if side == .answer, settings.showNoteExtras, let noteId = currentCard?.noteId,
           let extra = NoteExtraStore.extra(for: noteId) {
            body += NoteExtraRenderer.html(extra)
        }
        page = CardRenderer.page(
            body: body,
            css: rendered.css,
            cardOrd: rendered.cardOrd,
            nightMode: nightMode,
            side: side
        )
        pageID += 1
    }

    /// 카드가 화면에 뜬 뒤에 할 일: 미뤄 둔 저장, 정답 버튼 간격 계산, 다음 카드 미리 렌더링.
    /// 미리 열어 둘 소리 파일 이름을 돌려준다.
    func cardDidAppear() -> [String] {
        flushSave()
        guard phase == .question, let card = currentCard else { return [] }

        let now = Date()
        readyPreviews = (now, makePreviews(for: card, at: now))

        var sounds = rendered?.answerAutoplaySounds ?? []
        if let id = upcomingId, prefetched?.card.id != id {
            do {
                prefetched = try prepare(cardId: id)
            } catch {
                prefetched = nil
                logger.error("다음 카드 준비 실패: \(error.localizedDescription, privacy: .public)")
            }
        }
        sounds += prefetched?.rendered.questionSounds ?? []
        return sounds
    }

    /// 답한 내용을 디스크에 저장한다. 다음 카드가 뜬 뒤, 화면을 떠날 때, 앱이 백그라운드로 갈 때 부른다.
    func flushSave() {
        guard needsSave else { return }
        needsSave = false
        do {
            try Perf.measure("context.save") { try context.save() }
        } catch {
            logger.error("저장 실패: \(error.localizedDescription, privacy: .public)")
            phase = .failed("답을 저장하지 못했습니다: \(error.localizedDescription)")
        }
    }

    // MARK: 정답 보기 / 답하기

    func showAnswer() {
        guard phase == .question, let card = currentCard else { return }
        // 앞면이 뜬 뒤 미리 계산해 둔 간격을 쓴다. 오래 머물렀으면 다시 계산한다(표시용).
        if let ready = readyPreviews, Date().timeIntervalSince(ready.at) < 60 {
            previews = ready.items
        } else {
            previews = makePreviews(for: card, at: Date())
        }
        phase = .answer
        updatePage()
    }

    private func makePreviews(for card: StudyCard, at now: Date) -> [ButtonPreview] {
        do {
            // 표시용 미리보기. 저장할 때는 버튼을 누른 시각으로 다시 계산한다.
            let intervals = try ReviewScheduling.previewIntervals(card: card.fsrsCard, at: now, fsrs: fsrs)
            return [Rating.again, .hard, .good, .easy].map { rating in
                ButtonPreview(rating: rating, intervalText: IntervalFormatter.string(seconds: intervals[rating] ?? 0))
            }
        } catch {
            logger.error("FSRS 미리보기 실패: \(error.localizedDescription, privacy: .public)")
            return []
        }
    }

    func answer(_ rating: Rating) {
        guard phase == .answer, let card = currentCard else { return }
        do {
            // 정답을 연 시각이 아니라 버튼을 누른 시각을 기준으로 일정을 잡는다.
            let answeredAt = Date()
            let item = try ReviewScheduling.answer(card: card.fsrsCard, rating: rating, answeredAt: answeredAt, fsrs: fsrs)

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
                reviewedAt: answeredAt,
                rating: rating.rawValue,
                stateBefore: before.state,
                stability: item.card.stability,
                difficulty: item.card.difficulty,
                isImported: false
            ))
            // 저장은 다음 카드가 화면에 뜬 뒤에 한다(cardDidAppear).
            needsSave = true
            QueueCardCache.shared.update(card)
            undoStack.append(entry)
            canUndo = true
            reviewedCount += 1
            #if DEBUG
            logger.debug("ANSWER card=\(card.id) rating=\(rating.rawValue) before=\(before.state.rawValue) due=\(item.card.due.timeIntervalSince1970)")
            #endif
            try advance(adding: DoneReview(deckId: card.deckId, stateBefore: before.state, cardId: card.id))
        } catch {
            phase = .failed("답을 저장하지 못했습니다: \(error.localizedDescription)")
        }
    }

    /// 마지막 답변 되돌리기: 답하기 전 상태로 복원하고 ReviewRecord를 지운다.
    func undo() {
        guard let entry = undoStack.popLast() else { return }
        canUndo = !undoStack.isEmpty
        // 아직 저장하지 않은 기록이 있으면 먼저 저장해서, 아래 삭제가 그 기록을 찾게 한다.
        flushSave()
        do {
            let cardId = entry.cardId
            let recordId = entry.recordId
            guard let card = try context.fetch(FetchDescriptor<StudyCard>(predicate: #Predicate { $0.id == cardId })).first else {
                loadNext()
                return
            }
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
            try context.delete(model: ReviewRecord.self, where: #Predicate { $0.id == recordId })
            try context.save()
            reviewedCount = max(0, reviewedCount - 1)
            QueueCardCache.shared.update(card, undone: true)

            let now = Date()
            if let current = snapshot, current.dayStart == studyDay.start(of: now) {
                snapshot = current.applying(cards: try QueueCardCache.shared.cards(context: context), removingLastDoneFor: cardId, now: now)
            } else {
                try reloadSnapshot(now: now)
            }
            if let snapshot {
                counts = snapshot.queue(for: deckId, sessionStart: sessionStart).counts
                summary = nil
            }

            // 되돌린 카드를 다시 보여준다. 방금까지 보던 카드는 그다음에 나올 테니 준비된 채로 둔다.
            if let shown = currentCard, let shownRendered = rendered, shown.id != cardId {
                prefetched = PreparedCard(card: shown, rendered: shownRendered, pronunciation: pronunciation)
                upcomingId = shown.id
            } else {
                prefetched = nil
                upcomingId = nil
            }
            present(try render(card))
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

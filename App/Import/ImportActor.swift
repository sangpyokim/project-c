import Foundation
import SwiftData
import AnkiKit
import FSRS

struct ImportProgress: Sendable {
    var fraction: Double
    var message: String
}

struct ImportSummary: Sendable, Equatable {
    var deckCount: Int
    var noteCount: Int
    var insertedCards: Int
    var keptCards: Int
    var mediaCount: Int
    var importedReviews: Int
    var duration: TimeInterval
}

/// apkg 가져오기를 백그라운드에서 실행한다.
@ModelActor
actor ImportActor {
    /// 몇 개마다 나눠서 저장할지
    static let batchSize = 500

    func run(
        apkg: URL,
        workDirectory: URL,
        mediaDirectory: URL,
        desiredRetention: Double,
        maximumInterval: Double,
        progress: @escaping @Sendable (ImportProgress) -> Void
    ) throws -> ImportSummary {
        let start = Date()
        progress(ImportProgress(fraction: 0, message: "압축을 푸는 중…"))

        let package = try ApkgReader.open(apkg: apkg, workingDirectory: workDirectory)
        defer { try? FileManager.default.removeItem(at: package.directory) }
        let collection = package.collection

        // 진행률 = 미디어 풀기 + 노트 저장 + 카드 저장
        let total = Double(max(1, package.media.count + collection.notes.count + collection.cards.count))
        var done = 0
        func report(_ message: String) {
            progress(ImportProgress(fraction: min(1, Double(done) / total), message: message))
        }

        // 1. 미디어
        let mediaCount = try package.extractMedia(to: mediaDirectory) { current, count in
            done = current
            if current % 50 == 0 || current == count {
                report("미디어 저장 중… \(current)/\(count)")
            }
        }
        done = package.media.count

        // 2. 기존 ID를 한 번에 읽는다.
        let existingNotetypes = try modelContext.fetch(FetchDescriptor<StudyNotetype>())
        let existingDecks = try modelContext.fetch(FetchDescriptor<StudyDeck>())
        var noteIdDescriptor = FetchDescriptor<StudyNote>()
        noteIdDescriptor.propertiesToFetch = [\.id]
        var cardIdDescriptor = FetchDescriptor<StudyCard>()
        cardIdDescriptor.propertiesToFetch = [\.id]
        var reviewIdDescriptor = FetchDescriptor<ReviewRecord>()
        reviewIdDescriptor.propertiesToFetch = [\.id]
        let existing = ExistingImportIDs(
            notetypes: Set(existingNotetypes.map(\.id)),
            decks: Set(existingDecks.map(\.id)),
            notes: Set(try modelContext.fetch(noteIdDescriptor).map(\.id)),
            cards: Set(try modelContext.fetch(cardIdDescriptor).map(\.id)),
            reviews: Set(try modelContext.fetch(reviewIdDescriptor).map(\.id))
        )
        let plan = ImportMerge.plan(for: collection, existing: existing)

        // 3. 노트타입: 갱신 또는 추가
        let notetypeById = Dictionary(existingNotetypes.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        for notetype in collection.notetypes {
            if let stored = notetypeById[notetype.id] {
                stored.update(from: notetype)
            } else {
                modelContext.insert(StudyNotetype(notetype))
            }
        }

        // 4. 덱: 이름만 갱신, 사용자가 바꾼 한도는 유지
        let deckById = Dictionary(existingDecks.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let visibleDecks = collection.visibleDecks
        for deck in visibleDecks {
            let stored = deckById[deck.id]
            let merged = ImportMerge.mergeDeck(
                existing: stored.map { StoredDeckSettings(id: $0.id, name: $0.name, newCardsPerDay: $0.newCardsPerDay, reviewsPerDay: $0.reviewsPerDay) },
                incoming: deck
            )
            if let stored {
                stored.name = merged.name
                stored.newCardsPerDay = merged.newCardsPerDay
                stored.reviewsPerDay = merged.reviewsPerDay
            } else {
                modelContext.insert(StudyDeck(id: merged.id, name: merged.name))
            }
        }
        try modelContext.save()

        // 5. 노트: 내용 갱신 또는 추가
        let notesToUpdate = Set(plan.notesToUpdate)
        var storedNotes: [Int64: StudyNote] = [:]
        if !notesToUpdate.isEmpty {
            storedNotes = Dictionary(try modelContext.fetch(FetchDescriptor<StudyNote>()).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        }
        for (index, note) in collection.notes.enumerated() {
            if let stored = storedNotes[note.id] {
                stored.update(from: note)
            } else {
                modelContext.insert(StudyNote(note))
            }
            done += 1
            if (index + 1) % Self.batchSize == 0 {
                try modelContext.save()
                report("노트 저장 중… \(index + 1)/\(collection.notes.count)")
            }
        }
        try modelContext.save()

        // 6. 카드: 있으면 학습 상태 유지(덱만 반영), 없으면 추가. revlog는 새 id만 ReviewRecord로.
        let fsrs = SchedulerFactory.makeFSRS(desiredRetention: desiredRetention, maximumInterval: maximumInterval)
        let revlogByCard = Dictionary(grouping: collection.revlog, by: \.cardId)
        let reviewIdsToInsert = Set(plan.reviewsToInsert)
        var storedCards: [Int64: StudyCard] = [:]
        if !plan.cardsToKeep.isEmpty {
            storedCards = Dictionary(try modelContext.fetch(FetchDescriptor<StudyCard>()).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        }

        var inserted = 0
        var kept = 0
        var importedReviews = 0
        for (index, card) in collection.cards.enumerated() {
            let (schedule, reviews) = AnkiScheduleConverter.convert(
                card: card,
                revlog: revlogByCard[card.id] ?? [],
                creationTime: collection.creationTime,
                importDate: start,
                fsrs: fsrs
            )
            if let stored = storedCards[card.id] {
                let merged = ImportMerge.mergeCard(
                    existing: StoredCardState(id: stored.id, schedule: stored.schedule),
                    incoming: StoredCardState(id: card.id, schedule: schedule)
                )
                stored.deckId = merged.schedule.deckId
                kept += 1
            } else {
                modelContext.insert(StudyCard(id: card.id, noteId: card.noteId, ord: card.ord, schedule: schedule))
                inserted += 1
            }
            for review in reviews where reviewIdsToInsert.contains(review.revlogId) {
                modelContext.insert(ReviewRecord(
                    id: review.revlogId,
                    cardId: review.cardId,
                    deckId: schedule.deckId,
                    reviewedAt: review.reviewedAt,
                    rating: review.rating,
                    stateBefore: review.stateBefore,
                    stability: review.stability,
                    difficulty: review.difficulty,
                    isImported: true
                ))
                importedReviews += 1
            }
            done += 1
            if (index + 1) % Self.batchSize == 0 {
                try modelContext.save()
                report("카드 저장 중… \(index + 1)/\(collection.cards.count)")
            }
        }
        try modelContext.save()
        progress(ImportProgress(fraction: 1, message: "완료"))

        return ImportSummary(
            deckCount: visibleDecks.count,
            noteCount: collection.notes.count,
            insertedCards: inserted,
            keptCards: kept,
            mediaCount: mediaCount,
            importedReviews: importedReviews,
            duration: Date().timeIntervalSince(start)
        )
    }
}

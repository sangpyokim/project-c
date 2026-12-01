import Foundation
import SwiftData
import Observation
import AnkiKit

/// 덱 목록 한 줄
struct DeckRow: Identifiable, Equatable {
    let id: Int64
    let name: String
    let fullName: String
    let depth: Int
    let hasChildren: Bool
    let isExpanded: Bool
    let counts: DeckCounts
}

/// 덱 트리와 새 카드/학습/복습 개수를 계산한다.
@MainActor
@Observable
final class DeckListModel {
    private(set) var rows: [DeckRow] = []
    private(set) var totalDeckCount = 0
    private(set) var lastError: String?

    func reload(context: ModelContext, now: Date = Date()) {
        do {
            let decks = try context.fetch(FetchDescriptor<StudyDeck>())
            let snapshot = try StudySnapshot.load(context: context, now: now)
            totalDeckCount = decks.count

            // 이름으로 트리 구성 (Anki처럼 대소문자 무시 정렬)
            let byId = Dictionary(decks.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            var children: [Int64?: [StudyDeck]] = [:]
            for deck in decks {
                children[snapshot.hierarchy.parent[deck.id], default: []].append(deck)
            }
            for key in children.keys {
                children[key]?.sort { $0.name.compare($1.name, options: [.caseInsensitive, .numeric]) == .orderedAscending }
            }

            var result: [DeckRow] = []
            func visit(_ deck: StudyDeck, depth: Int) {
                let kids = children[deck.id] ?? []
                result.append(DeckRow(
                    id: deck.id,
                    name: deck.shortName,
                    fullName: deck.name,
                    depth: depth,
                    hasChildren: !kids.isEmpty,
                    isExpanded: deck.isExpanded,
                    counts: snapshot.queue(for: deck.id).counts
                ))
                if deck.isExpanded {
                    for child in kids { visit(child, depth: depth + 1) }
                }
            }
            for root in children[nil] ?? [] where byId[root.id] != nil {
                visit(root, depth: 0)
            }
            rows = result
            lastError = nil
        } catch {
            lastError = "덱 목록을 읽지 못했습니다: \(error.localizedDescription)"
        }
    }

    func toggleExpanded(_ deckId: Int64, context: ModelContext) {
        let descriptor = FetchDescriptor<StudyDeck>(predicate: #Predicate { $0.id == deckId })
        if let deck = try? context.fetch(descriptor).first {
            deck.isExpanded.toggle()
            try? context.save()
            reload(context: context)
        }
    }
}

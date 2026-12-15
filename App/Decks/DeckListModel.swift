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
    /// 한 번이라도 공부한 카드 / 총 카드 (하위 덱, 일시정지 카드 포함)
    var progress = StudyProgress(studied: 0, total: 0)
}

/// 덱 트리와 새 카드/학습/복습 개수를 계산한다.
@MainActor
@Observable
final class DeckListModel {
    private(set) var rows: [DeckRow] = []
    private(set) var totalDeckCount = 0
    /// 덱 목록 상단 "오늘 공부" 요약
    private(set) var summary: StudySummary?
    /// 요약의 "오늘 공부 시작"에서 덱을 고를 때 쓰는 이름과 개수
    private(set) var deckNames: [Int64: String] = [:]
    private(set) var deckCounts: [Int64: DeckCounts] = [:]
    /// 오늘 공부량과 전체 진도
    private(set) var todayStats = TodayStudyStats(cards: 0, newCards: 0, reviews: 0)
    private(set) var overallProgress = StudyProgress(studied: 0, total: 0)
    /// 지금 볼 수 있는 카드 수 (아이콘 배지)
    private(set) var dueNowCount = 0
    private(set) var lastError: String?

    func reload(context: ModelContext, now: Date = Date()) {
        Perf.measure("deckList.reload") { reloadNow(context: context, now: now) }
        Perf.launchMilestone("deckList")
    }

    private func reloadNow(context: ModelContext, now: Date) {
        do {
            let decks = try context.fetch(FetchDescriptor<StudyDeck>())
            let snapshot = try StudySnapshot.load(context: context, now: now)
            totalDeckCount = decks.count
            let progress = snapshot.deckProgress
            // 보이지 않는 덱도 "오늘 공부 시작"에서 쓰므로 전부 한 번에 계산한다.
            let queues = snapshot.queues(for: decks.map(\.id))
            var countsById: [Int64: DeckCounts] = [:]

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
                let counts = queues[deck.id]?.counts ?? snapshot.queue(for: deck.id).counts
                countsById[deck.id] = counts
                result.append(DeckRow(
                    id: deck.id,
                    name: deck.shortName,
                    fullName: deck.name,
                    depth: depth,
                    hasChildren: !kids.isEmpty,
                    isExpanded: deck.isExpanded,
                    counts: counts,
                    progress: progress[deck.id] ?? StudyProgress(studied: 0, total: 0)
                ))
                if deck.isExpanded {
                    for child in kids { visit(child, depth: depth + 1) }
                }
            }
            for root in children[nil] ?? [] where byId[root.id] != nil {
                visit(root, depth: 0)
            }
            rows = result
            summary = snapshot.overallSummary
            todayStats = snapshot.todayStats
            overallProgress = snapshot.overallProgress
            dueNowCount = snapshot.dueNowCount
            deckNames = Dictionary(decks.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
            for root in summary?.availableDeckIds ?? [] where countsById[root] == nil {
                countsById[root] = queues[root]?.counts ?? snapshot.queue(for: root).counts
            }
            deckCounts = countsById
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

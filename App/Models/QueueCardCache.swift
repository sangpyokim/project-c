import Foundation
import SwiftData
import AnkiKit

/// 큐 계산에 쓰는 카드 목록(QueueCard)을 메모리에 들고 있는다.
///
/// 카드 3155장을 SwiftData에서 매번 읽으면 구형 iPhone 저전력 모드에서 수백 ms가 걸린다.
/// 처음 한 번만 읽고, 그 뒤에는 답하거나 되돌린 카드만 고친다.
/// 카드 일정이 바뀌는 곳은 가져오기, 답하기, 되돌리기 세 군데뿐이다.
/// 가져오기는 다른 컨텍스트에서 쓰므로 끝나면(실패해도) `invalidate()`로 비운다.
@MainActor
final class QueueCardCache {
    static let shared = QueueCardCache()

    private var cards: [QueueCard]?
    private var indexById: [Int64: Int] = [:]

    func cards(context: ModelContext) throws -> [QueueCard] {
        if let cards { return cards }
        // 새 카드 순서로 정렬해 둔다. 큐를 계산할 때마다 3155장을 정렬하면 느린데,
        // 이미 정렬된 배열은 거의 공짜로 정렬된다. 답해도 newPosition은 바뀌지 않으므로 순서가 유지된다.
        let loaded = try Perf.measure("cache.loadCards") {
            try context.fetch(FetchDescriptor<StudyCard>())
                .map(\.queueCard)
                .sorted { ($0.newPosition, $0.id) < ($1.newPosition, $1.id) }
        }
        cards = loaded
        indexById = Dictionary(loaded.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { a, _ in a })
        return loaded
    }

    /// 답하거나 되돌린 카드 하나를 고친다. 모르는 카드면 다음에 다시 읽게 비운다.
    func update(_ card: StudyCard) {
        guard cards != nil else { return }
        guard let index = indexById[card.id] else {
            invalidate()
            return
        }
        cards?[index] = card.queueCard
    }

    func invalidate() {
        cards = nil
        indexById = [:]
    }
}

import Foundation
import SwiftData
import AnkiKit

/// 큐 계산에 쓰는 카드 목록(QueueCard)을 메모리에 들고 있는다.
///
/// 카드 3155장을 SwiftData에서 매번 읽으면 구형 iPhone 저전력 모드에서 수백 ms가 걸린다.
/// 처음 한 번만 읽고, 그 뒤에는 답하거나 되돌린 카드만 고친다.
/// 카드 일정이 바뀌는 곳은 가져오기, 답하기, 되돌리기 세 군데뿐이다.
/// 가져오기는 다른 컨텍스트에서 쓰므로 끝나면(실패해도) `invalidate()`로 비운다.
///
/// 앱을 켜면 저장소를 연 직후 `preload(container:)`로 백그라운드에서 읽기 시작한다.
/// 화면을 준비하는 동안 같이 읽으므로 덱 목록이 카드를 기다리는 시간이 줄어든다.
@MainActor
final class QueueCardCache {
    static let shared = QueueCardCache()

    private var cards: [QueueCard]?
    private var indexById: [Int64: Int] = [:]
    private var preloading: PreloadResult?

    /// 백그라운드 컨텍스트에서 카드 목록을 미리 읽는다. 앱을 켤 때 한 번 부른다.
    func preload(container: ModelContainer) {
        guard cards == nil, preloading == nil else { return }
        let result = PreloadResult()
        preloading = result
        DispatchQueue.global(qos: .userInitiated).async {
            let start = Perf.now()
            let loaded = try? Self.fetch(in: ModelContext(container))
            Perf.log("cache.preload \(loaded?.count ?? -1)장 \(Perf.ms(since: start))ms")
            result.finish(loaded)
        }
    }

    func cards(context: ModelContext) throws -> [QueueCard] {
        if let cards { return cards }
        if let pending = preloading {
            preloading = nil
            if let loaded = Perf.measure("cache.waitPreload", { pending.wait() }) {
                store(loaded)
                return loaded
            }
        }
        let loaded = try Perf.measure("cache.loadCards") { try Self.fetch(in: context) }
        store(loaded)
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
        // 읽는 중이던 결과는 가져오기 전 데이터일 수 있으므로 버린다.
        preloading = nil
    }

    private func store(_ loaded: [QueueCard]) {
        cards = loaded
        indexById = Dictionary(loaded.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { a, _ in a })
    }

    /// 큐에 필요한 열(16개 중 6개)만 읽어 새 카드 순서로 정렬한다.
    /// 큐를 계산할 때마다 3155장을 정렬하면 느린데, 이미 정렬된 배열은 거의 공짜로 정렬된다.
    /// 답해도 newPosition은 바뀌지 않으므로 순서가 유지된다.
    nonisolated private static func fetch(in context: ModelContext) throws -> [QueueCard] {
        var descriptor = FetchDescriptor<StudyCard>()
        descriptor.propertiesToFetch = [\.id, \.deckId, \.stateRaw, \.due, \.newPosition, \.isSuspended]
        return try context.fetch(descriptor)
            .map(\.queueCard)
            .sorted { ($0.newPosition, $0.id) < ($1.newPosition, $1.id) }
    }
}

/// 백그라운드에서 읽은 카드 목록을 메인 스레드에 넘긴다. 아직 읽는 중이면 끝날 때까지 기다린다.
private final class PreloadResult: @unchecked Sendable {
    private let lock = NSLock()
    private let done = DispatchSemaphore(value: 0)
    private var value: [QueueCard]?

    func finish(_ cards: [QueueCard]?) {
        lock.lock()
        value = cards
        lock.unlock()
        done.signal()
    }

    func wait() -> [QueueCard]? {
        done.wait()
        done.signal()
        lock.lock()
        defer { lock.unlock() }
        return value
    }
}
